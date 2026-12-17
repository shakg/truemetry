import Foundation
@testable import MeasureCore

func approx(_ a: Double, _ b: Double, _ tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }
func approx(_ a: Vec3, _ b: Vec3, _ tol: Double = 1e-9) -> Bool { (a - b).norm <= tol }
func approx(_ a: Vec2, _ b: Vec2, _ tol: Double = 1e-9) -> Bool { (a - b).norm <= tol }

/// Synthetic scenes: a posed camera and analytic planes, rendered to depth maps.
enum Scene {
    static let photoSize = Vec2(1920, 1440)
    static let intrinsics = CameraIntrinsics(fx: 1500, fy: 1500, cx: 960, cy: 720, imageSize: photoSize)

    /// Camera at `position` looking toward `target`, with world +y as up.
    static func camera(at position: Vec3, lookingAt target: Vec3) -> CameraModel {
        let back = (position - target).normalized()!            // camera +z points backward
        let right = Vec3(0, 1, 0).cross(back).normalized()!
        let up = back.cross(right)
        let pose = Matrix4(rotation: Matrix3(columns: right, up, back), translation: position)
        return CameraModel(intrinsics: intrinsics, cameraToWorld: pose)!
    }

    /// Gaussian noise from a seeded generator (Box–Muller).
    struct Noise {
        var rng: SplitMix64
        init(seed: UInt64) { rng = SplitMix64(seed: seed) }
        mutating func uniform() -> Double { Double(rng.next() >> 11) / Double(1 << 53) }
        mutating func gaussian(_ sigma: Double) -> Double {
            let u1 = max(uniform(), 1e-12), u2 = uniform()
            return sigma * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
        }
    }

    /// Renders z-depth of the nearest plane hit per depth pixel (0 where nothing is hit).
    static func renderDepth(
        camera: CameraModel, planes: [Plane], size: (Int, Int) = (256, 192),
        noise: Double = 0, seed: UInt64 = 1, confidence: ((Int, Int) -> UInt8)? = nil
    ) -> DepthMap {
        let (w, h) = size
        let dCam = CameraModel(intrinsics: camera.intrinsics.scaled(to: Vec2(Double(w), Double(h))),
                               cameraToWorld: camera.cameraToWorld)!
        var n = Noise(seed: seed)
        var depth = [Float](repeating: 0, count: w * h)
        var conf = [UInt8](repeating: 2, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let ray = dCam.ray(throughPixel: Vec2(Double(x) + 0.5, Double(y) + 0.5))
                let hits = planes.compactMap { ray.intersect($0) }
                guard let best = hits.min(by: { $0.t < $1.t }) else { continue }
                depth[y * w + x] = Float(dCam.zDepth(of: best.point) + n.gaussian(noise))
                if let confidence { conf[y * w + x] = confidence(x, y) }
            }
        }
        return DepthMap(width: w, height: h, depth: depth, confidence: conf)
    }

    /// Plane anchor whose local y axis is `normal`, at `origin`.
    static func anchor(origin: Vec3, normal: Vec3, extent: Vec2, alignment: PlaneAlignment,
                       classification: String = "none", boundary: [Vec2] = []) -> SurfacePlane {
        let y = normal.normalized()!
        let x = y.anyPerpendicular()
        let z = x.cross(y)
        return SurfacePlane(alignment: alignment, classification: classification,
                            transform: Matrix4(rotation: Matrix3(columns: x, y, z), translation: origin),
                            extent: extent, boundary: boundary)
    }
}
