import Foundation

/// ARKit depth confidence: 0 low, 1 medium, 2 high.
public enum DepthConfidence: UInt8, Sendable, Comparable, Codable {
    case low = 0
    case medium = 1
    case high = 2

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Row-major depth image in metres (z-depth along the camera axis), with optional confidence.
/// Pixel (x, y) covers [x, x+1) × [y, y+1); its sample sits at the pixel centre.
public struct DepthMap: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var depth: [Float]
    /// Same size as `depth`, values 0...2. Empty means all high.
    public var confidence: [UInt8]

    public init(width: Int, height: Int, depth: [Float], confidence: [UInt8] = []) {
        precondition(width > 0 && height > 0 && depth.count == width * height, "Depth size mismatch")
        precondition(confidence.isEmpty || confidence.count == depth.count, "Confidence size mismatch")
        self.width = width
        self.height = height
        self.depth = depth
        self.confidence = confidence
    }

    public var size: Vec2 { Vec2(Double(width), Double(height)) }

    public func depthAt(_ x: Int, _ y: Int) -> Float { depth[y * width + x] }

    public func confidenceAt(_ x: Int, _ y: Int) -> DepthConfidence {
        confidence.isEmpty ? .high : DepthConfidence(rawValue: min(confidence[y * width + x], 2)) ?? .low
    }

    /// Valid sample: inside, finite, positive, and at least `minConfidence`.
    public func validDepth(_ x: Int, _ y: Int, minConfidence: DepthConfidence) -> Double? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let d = depthAt(x, y)
        guard d.isFinite, d > 0, confidenceAt(x, y) >= minConfidence else { return nil }
        return Double(d)
    }

    /// Bilinear depth at continuous depth-image coordinates. Nil when any of the four
    /// neighbours is invalid, so depth is never blended across a hole.
    public func bilinear(at p: Vec2, minConfidence: DepthConfidence = .medium) -> Double? {
        let u = p.x - 0.5, v = p.y - 0.5
        let x0 = Int(u.rounded(.down)), y0 = Int(v.rounded(.down))
        let fx = u - Double(x0), fy = v - Double(y0)
        // Clamp at the outer half-pixel border.
        let xs = (max(0, min(width - 1, x0)), max(0, min(width - 1, x0 + 1)))
        let ys = (max(0, min(height - 1, y0)), max(0, min(height - 1, y0 + 1)))
        guard p.x >= 0, p.y >= 0, p.x <= Double(width), p.y <= Double(height),
              let d00 = validDepth(xs.0, ys.0, minConfidence: minConfidence),
              let d10 = validDepth(xs.1, ys.0, minConfidence: minConfidence),
              let d01 = validDepth(xs.0, ys.1, minConfidence: minConfidence),
              let d11 = validDepth(xs.1, ys.1, minConfidence: minConfidence) else { return nil }
        let top = d00 * (1 - fx) + d10 * fx
        let bottom = d01 * (1 - fx) + d11 * fx
        return top * (1 - fy) + bottom * fy
    }
}

/// How a depth hit was resolved.
public enum DepthHitMethod: String, Sendable, Codable {
    /// Ray intersected with a plane fitted to the depth window.
    case planeFit
    /// Fit failed or was too rough; bilinear depth at the pixel.
    case bilinear
}

public struct DepthHit: Equatable, Sendable {
    public var point: Vec3
    /// Surface normal from the plane fit (nil for bilinear).
    public var normal: Vec3?
    /// RMS of the fit, or the window's depth spread for bilinear (metres).
    public var fitRMS: Double
    public var method: DepthHitMethod
    /// Valid high-confidence samples in the window.
    public var samples: Int
    public var distance: Double
}

public enum DepthRefusal: Error, Equatable, Sendable {
    case outsideImage
    case noValidDepth
}

/// Resolves a photo pixel to a 3D point from LiDAR depth (PRD "Depth hit").
public struct DepthHitTester: Sendable {
    public var windowRadius = 4            // 9 x 9 window
    public var ransacThreshold = 0.01      // 1 cm
    public var maxFitRMS = 0.015           // 1.5 cm, above this fall back to bilinear
    public var minSamples = 12
    /// A fit must explain at least this share of the window, else the surface is too rough.
    public var minInlierRatio = 0.5
    public var windowConfidence = DepthConfidence.high

    public init() {}

    /// - Parameters:
    ///   - pixel: tap in photo pixels.
    ///   - camera: photo camera (intrinsics at photo resolution).
    ///   - depth: depth map covering the same field of view.
    public func hit(pixel: Vec2, camera: CameraModel, depth: DepthMap) -> Result<DepthHit, DepthRefusal> {
        guard camera.intrinsics.contains(pixel: pixel) else { return .failure(.outsideImage) }
        let dIntr = camera.intrinsics.scaled(to: depth.size)
        guard let dCam = CameraModel(intrinsics: dIntr, cameraToWorld: camera.cameraToWorld) else {
            return .failure(.noValidDepth)
        }
        let scale = Vec2(depth.size.x / camera.intrinsics.imageSize.x, depth.size.y / camera.intrinsics.imageSize.y)
        let dp = pixel * scale
        let ray = camera.ray(throughPixel: pixel)

        let window = samples(around: dp, camera: dCam, depth: depth)
        if window.count >= minSamples,
           let fit = PlaneFitter.ransac(window.map(\.world), threshold: ransacThreshold, minInliers: minSamples),
           fit.rms <= maxFitRMS,
           fit.inlierRatio >= minInlierRatio,
           abs(fit.plane.normal.dot(ray.direction)) > 0.1,   // not grazing
           let h = ray.intersect(fit.plane),
           isConsistent(h.point, with: window.map(\.world), camera: camera) {
            let n = fit.plane.normal.dot(ray.direction) < 0 ? fit.plane.normal : -fit.plane.normal
            return .success(DepthHit(point: h.point, normal: n, fitRMS: fit.rms, method: .planeFit,
                                     samples: window.count, distance: h.t))
        }

        guard let z = depth.bilinear(at: dp) else { return .failure(.noValidDepth) }
        let p = camera.unproject(pixel: pixel, zDepth: z)
        // Roughness proxy: spread of the window's z-depths around the bilinear value.
        let spread: Double
        if window.isEmpty {
            spread = 0
        } else {
            let s2 = window.map { ($0.zDepth - z) * ($0.zDepth - z) }.reduce(0, +) / Double(window.count)
            spread = s2.squareRoot()
        }
        return .success(DepthHit(point: p, normal: nil, fitRMS: spread, method: .bilinear,
                                 samples: window.count, distance: (p - camera.position).norm))
    }

    struct Sample {
        var world: Vec3
        var zDepth: Double
    }

    func samples(around dp: Vec2, camera: CameraModel, depth: DepthMap) -> [Sample] {
        let cx = Int(dp.x.rounded(.down)), cy = Int(dp.y.rounded(.down))
        var out: [Sample] = []
        out.reserveCapacity((2 * windowRadius + 1) * (2 * windowRadius + 1))
        for y in (cy - windowRadius)...(cy + windowRadius) {
            for x in (cx - windowRadius)...(cx + windowRadius) {
                guard let d = depth.validDepth(x, y, minConfidence: windowConfidence) else { continue }
                let center = Vec2(Double(x) + 0.5, Double(y) + 0.5)
                out.append(Sample(world: camera.unproject(pixel: center, zDepth: d), zDepth: d))
            }
        }
        return out
    }

    /// The hit must lie within the window's depth range (plus a small margin), so a fit
    /// cannot extrapolate far beyond the data it came from.
    private func isConsistent(_ p: Vec3, with window: [Vec3], camera: CameraModel) -> Bool {
        let zs = window.map { camera.zDepth(of: $0) }
        guard let lo = zs.min(), let hi = zs.max() else { return false }
        let z = camera.zDepth(of: p)
        let margin = 0.02 + 0.1 * (hi - lo)
        return z >= lo - margin && z <= hi + margin
    }
}
