#if os(iOS)
import ARKit
import CoreImage
import ImageIO
import Foundation
import MeasureCore
import Observation
import RealityKit
import UIKit

/// Owns the AR session for the capture screen: plane overlay, tracking hints, LiDAR
/// range, and the shutter that turns the current frame into a capture bundle.
@MainActor
@Observable
public final class CaptureController: NSObject {
    public enum DepthRange: Equatable, Sendable {
        case good(Double)
        case tooClose(Double)
        case tooFar(Double)
        case none
    }

    public let arView: ARView
    public let tier: DeviceTier
    /// Plain-words tracking problem, nil when tracking is normal (CAP-4).
    public private(set) var trackingMessage: String? = "Starting camera"
    public private(set) var isTrackingNormal = false
    public private(set) var planeCount = 0
    public private(set) var hasFloor = false
    public private(set) var hasWall = false
    /// Distance at the screen centre on LiDAR devices (CAP-2).
    public private(set) var depthRange: DepthRange = .none
    public private(set) var isSaving = false
    /// Session failure in plain words, e.g. camera access turned off.
    public private(set) var failure: String?

    // MARK: Live measuring (MEA-2)

    /// What the centre of the screen hits now; nil when it hits no surface.
    public private(set) var reticle: ResolvedPoint?
    /// Why the centre can't be measured, in plain words.
    public private(set) var reticleRefusal: String?
    /// Points of the distance being placed (0 or 1).
    public private(set) var livePending: [ResolvedPoint] = []
    /// Finished live distances, in world coordinates of this session.
    public private(set) var liveMeasurements: [LiveMeasurement] = []
    @ObservationIgnored private var lastRaycast: TimeInterval = 0

    @ObservationIgnored private var planeEntities: [UUID: AnchorEntity] = [:]
    @ObservationIgnored private var planeIsHorizontal: [UUID: Bool] = [:]
    @ObservationIgnored private var lastDepthUpdate: TimeInterval = 0

    public init(tier: DeviceTier = TierDetector.current()) {
        self.tier = tier
        arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        super.init()
        arView.session.delegate = self
        arView.renderOptions.insert(.disableMotionBlur)
        arView.renderOptions.insert(.disableDepthOfField)
    }

    public var canCapture: Bool { isTrackingNormal && !isSaving }

    public func start() {
        guard ARWorldTrackingConfiguration.isSupported else { return }
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            config.frameSemantics.insert(.smoothedSceneDepth)
        }
        if let format = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            config.videoFormat = format
        }
        planeEntities.values.forEach { arView.scene.removeAnchor($0) }
        planeEntities = [:]
        planeIsHorizontal = [:]
        refreshPlaneStats()
        livePending = []
        liveMeasurements = []
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    public func pause() {
        arView.session.pause()
    }

    /// Adds the reticle point. The second point completes a distance.
    /// - Returns: true when a point was added.
    @discardableResult
    public func addLivePoint() -> Bool {
        guard let p = reticle else { return false }
        livePending.append(p)
        if livePending.count == 2 {
            if case .success(let r) = MeasurementCalculator.compute(.distance, points: livePending) {
                liveMeasurements.append(LiveMeasurement(points: livePending.map(\.world), result: r))
            }
            livePending = []
        }
        return true
    }

    public func undoLive() {
        if !livePending.isEmpty { livePending.removeLast() } else if !liveMeasurements.isEmpty { liveMeasurements.removeLast() }
    }

    /// Running distance from the pending point to the reticle.
    public var liveDraft: MeasurementResult? {
        guard let a = livePending.first, let b = reticle else { return nil }
        return try? MeasurementCalculator.compute(.distance, points: [a, b]).get()
    }

    /// Screen position of a world point in the AR view, nil when off screen or behind.
    public func project(_ world: Vec3) -> CGPoint? {
        let p = SIMD3<Float>(Float(world.x), Float(world.y), Float(world.z))
        guard let cam = arView.session.currentFrame?.camera else { return nil }
        let local = cam.transform.inverse * SIMD4<Float>(p, 1)
        guard local.z < 0 else { return nil }
        return arView.project(p)
    }

    private func updateReticle(_ frame: ARFrame) {
        guard frame.timestamp - lastRaycast > 0.08 else { return }
        lastRaycast = frame.timestamp
        let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
        let camPos = Vec3(Double(frame.camera.transform.columns.3.x), Double(frame.camera.transform.columns.3.y),
                          Double(frame.camera.transform.columns.3.z))
        // LiDAR: depth-backed estimated planes first; otherwise detected surfaces only.
        var hit: (ARRaycastResult, MeasurementSource)?
        if tier == .precision, let r = arView.raycast(from: center, allowing: .estimatedPlane, alignment: .any).first {
            hit = (r, .lidar)
        } else if let r = arView.raycast(from: center, allowing: .existingPlaneGeometry, alignment: .any).first {
            hit = (r, .surface)
        }
        guard let (r, source) = hit else {
            reticle = nil
            reticleRefusal = tier == .precision ? RefusalReason.noDepth.message : RefusalReason.noSurface.message
            return
        }
        let t = r.worldTransform
        let world = Vec3(Double(t.columns.3.x), Double(t.columns.3.y), Double(t.columns.3.z))
        var n = Vec3(Double(t.columns.1.x), Double(t.columns.1.y), Double(t.columns.1.z))
        if n.dot(camPos - world) < 0 { n = -n }
        let d = (world - camPos).norm
        let sigma = ErrorModel.forSource(source).sigma(cameraDistance: d)
        reticle = ResolvedPoint(world: world, source: source, sigma: sigma, cameraDistance: d, normal: n)
        reticleRefusal = nil
    }

    /// Takes a high-resolution frame and builds a capture bundle (CAP-3). Heavy encoding
    /// runs off the main actor so the AR view keeps rendering (CAP-5).
    /// - Parameter displayRotation: clockwise quarter turns from sensor to upright UI.
    public func capture(displayRotation: Int) async throws -> CapturedFrame {
        isSaving = true
        defer { isSaving = false }
        let raw = try await highResolutionFrame()
        let tier = self.tier
        return try await Task.detached(priority: .userInitiated) {
            try CapturedFrame.make(from: raw, tier: tier, displayRotation: displayRotation)
        }.value
    }

    private func highResolutionFrame() async throws -> RawFrame {
        let session = arView.session
        // Depth from the latest regular frame, in case the high-res frame has none.
        let fallbackDepth = session.currentFrame.flatMap { RawFrame.depth(of: $0) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RawFrame, Error>) in
            session.captureHighResolutionFrame { frame, error in
                if let frame {
                    cont.resume(returning: RawFrame(frame, fallbackDepth: fallbackDepth))
                } else {
                    cont.resume(throwing: error ?? CaptureError.noFrame)
                }
            }
        }
    }

    // MARK: Plane overlay (CAP-1)

    private func updatePlane(_ anchor: ARPlaneAnchor) {
        planeIsHorizontal[anchor.identifier] = anchor.alignment == .horizontal
        let geometry = anchor.geometry
        let positions = geometry.vertices.map { SIMD3<Float>($0.x, $0.y + 0.001, $0.z) }
        let indices = geometry.triangleIndices.map { UInt32($0) }
        var descriptor = MeshDescriptor(name: "plane")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return }

        if let entity = planeEntities[anchor.identifier],
           let model = entity.children.first as? ModelEntity {
            model.model?.mesh = mesh
            return
        }
        var material = UnlitMaterial(color: anchor.alignment == .horizontal ? .systemTeal : .systemYellow)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.22))
        let model = ModelEntity(mesh: mesh, materials: [material])
        let entity = AnchorEntity(anchor: anchor)
        entity.addChild(model)
        arView.scene.addAnchor(entity)
        planeEntities[anchor.identifier] = entity
    }

    private func removePlane(_ id: UUID) {
        planeIsHorizontal[id] = nil
        if let e = planeEntities.removeValue(forKey: id) { arView.scene.removeAnchor(e) }
    }

    private func refreshPlaneStats() {
        planeCount = planeIsHorizontal.count
        hasFloor = planeIsHorizontal.values.contains(true)
        hasWall = planeIsHorizontal.values.contains(false)
    }

    private func updateTracking(_ camera: ARCamera) {
        switch camera.trackingState {
        case .normal:
            isTrackingNormal = true
            trackingMessage = nil
        case .notAvailable:
            isTrackingNormal = false
            trackingMessage = "Camera not ready"
        case .limited(let reason):
            isTrackingNormal = false
            trackingMessage = switch reason {
            case .initializing: "Move the phone slowly"
            case .excessiveMotion: "Move slower"
            case .insufficientFeatures: "Point at something with more detail or light"
            case .relocalizing: "Hold still"
            @unknown default: "Move the phone slowly"
            }
        }
    }

    private func updateDepthRange(_ frame: ARFrame) {
        guard frame.timestamp - lastDepthUpdate > 0.2, let depth = frame.smoothedSceneDepth ?? frame.sceneDepth else { return }
        lastDepthUpdate = frame.timestamp
        let map = depth.depthMap
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map)
        guard let base = CVPixelBufferGetBaseAddress(map) else { return }
        let row = base.advanced(by: (h / 2) * CVPixelBufferGetBytesPerRow(map)).assumingMemoryBound(to: Float32.self)
        let d = Double(row[w / 2])
        depthRange = if !(d > 0) { .none } else if d < 0.5 { .tooClose(d) } else if d > 3 { .tooFar(d) } else { .good(d) }
    }
}

// The session delivers on the main queue (delegateQueue is nil); @preconcurrency makes
// the runtime check that instead of requiring Sendable ARFrame values.
extension CaptureController: @preconcurrency ARSessionDelegate {
    public func session(_ session: ARSession, didUpdate frame: ARFrame) {
        updateTracking(frame.camera)
        if tier == .precision { updateDepthRange(frame) }
        if isTrackingNormal { updateReticle(frame) } else { reticle = nil }
    }

    public func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        anchors.compactMap { $0 as? ARPlaneAnchor }.forEach(updatePlane)
        refreshPlaneStats()
    }

    public func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        anchors.compactMap { $0 as? ARPlaneAnchor }.forEach(updatePlane)
        refreshPlaneStats()
    }

    public func session(_ session: ARSession, didFailWithError error: Error) {
        if let e = error as? ARError, e.code == .cameraUnauthorized {
            failure = "Camera access is off. Turn it on in Settings > Truemetry."
        } else {
            failure = error.localizedDescription
        }
    }

    public func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        anchors.forEach { removePlane($0.identifier) }
        refreshPlaneStats()
    }
}

/// A distance measured live in the AR view; saved with the next capture.
public struct LiveMeasurement: Sendable, Equatable {
    public var points: [Vec3]
    public var result: MeasurementResult
}

public enum CaptureError: LocalizedError {
    case noFrame
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .noFrame: "The camera did not return a photo. Try again."
        case .encodingFailed: "The photo could not be saved. Try again."
        }
    }
}

/// Values copied out of an ARFrame on the delegate queue, so the frame is not retained.
struct RawFrame: @unchecked Sendable {
    let image: CVPixelBuffer
    let intrinsics: simd_float3x3
    let imageResolution: CGSize
    let transform: simd_float4x4
    let trackingState: String
    let planes: [SurfacePlane]
    let depth: DepthMap?

    init(_ frame: ARFrame, fallbackDepth: DepthMap?) {
        image = frame.capturedImage
        intrinsics = frame.camera.intrinsics
        imageResolution = frame.camera.imageResolution
        transform = frame.camera.transform
        trackingState = Self.describe(frame.camera.trackingState)
        planes = frame.anchors.compactMap { ($0 as? ARPlaneAnchor).map(Self.surfacePlane) }
        depth = Self.depth(of: frame) ?? fallbackDepth
    }

    static func describe(_ s: ARCamera.TrackingState) -> String {
        switch s {
        case .normal: "normal"
        case .notAvailable: "notAvailable"
        case .limited(.initializing): "limited.initializing"
        case .limited(.excessiveMotion): "limited.excessiveMotion"
        case .limited(.insufficientFeatures): "limited.insufficientFeatures"
        case .limited(.relocalizing): "limited.relocalizing"
        case .limited: "limited"
        }
    }

    static func surfacePlane(_ a: ARPlaneAnchor) -> SurfacePlane {
        let classification: String = switch a.classification {
        case .wall: "wall"
        case .floor: "floor"
        case .ceiling: "ceiling"
        case .table: "table"
        case .seat: "seat"
        case .window: "window"
        case .door: "door"
        default: "none"
        }
        return SurfacePlane(
            id: a.identifier,
            alignment: a.alignment == .horizontal ? .horizontal : .vertical,
            classification: classification,
            transform: Matrix4(a.transform),
            extent: Vec2(Double(a.planeExtent.width), Double(a.planeExtent.height)),
            extentCenter: Vec2(Double(a.center.x), Double(a.center.z)),
            boundary: a.geometry.boundaryVertices.map { Vec2(Double($0.x), Double($0.z)) }
        )
    }

    /// Depth and confidence as Float32 metres and UInt8, row-major without padding.
    static func depth(of frame: ARFrame) -> DepthMap? {
        guard let d = frame.smoothedSceneDepth ?? frame.sceneDepth else { return nil }
        let map = d.depthMap
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map)
        let depth: [Float] = copyRows(map, width: w, height: h, as: Float32.self)
        let confidence: [UInt8] = d.confidenceMap.map { copyRows($0, width: w, height: h, as: UInt8.self) } ?? []
        return DepthMap(width: w, height: h, depth: depth, confidence: confidence)
    }

    private static func copyRows<T>(_ buffer: CVPixelBuffer, width: Int, height: Int, as: T.Type) -> [T] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height else { return [] }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var out: [T] = []
        out.reserveCapacity(width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: T.self)
            out.append(contentsOf: UnsafeBufferPointer(start: row, count: width))
        }
        return out
    }
}

/// A finished capture: the bundle (with HEIC photo) and a small JPEG thumbnail.
public struct CapturedFrame: Sendable {
    public var bundle: CaptureBundle
    public var thumbnail: Data?

    static func make(from raw: RawFrame, tier: DeviceTier, displayRotation: Int) throws -> CapturedFrame {
        let context = CIContext()
        let image = CIImage(cvPixelBuffer: raw.image)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let heic = context.heifRepresentation(
                of: image, format: .RGBA8, colorSpace: space,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.85])
        else { throw CaptureError.encodingFailed }

        let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]
        let upright = image.oriented(orientations[((displayRotation % 4) + 4) % 4])
        let scale = 360 / max(upright.extent.width, upright.extent.height)
        let small = upright.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let thumb = context.jpegRepresentation(
            of: small, colorSpace: space,
            options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.7])

        let usable = (tier == .precision) ? raw.depth.flatMap { $0.depth.isEmpty ? nil : $0 } : nil
        let meta = CaptureMeta(
            deviceModel: DeviceModel.identifier, tier: tier, createdAt: Date(),
            imageSize: Vec2(Double(raw.imageResolution.width), Double(raw.imageResolution.height)),
            intrinsics: Matrix3(raw.intrinsics), cameraTransform: Matrix4(raw.transform),
            trackingState: raw.trackingState, displayRotation: displayRotation
        )
        return CapturedFrame(bundle: CaptureBundle(meta: meta, planes: raw.planes, depth: usable, photo: heic),
                             thumbnail: thumb)
    }
}

public enum DeviceModel {
    /// Hardware identifier such as "iPhone13,3".
    public static var identifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// Clockwise quarter turns from the landscape sensor image to an upright image for a
/// given interface orientation.
public func displayRotation(for orientation: UIInterfaceOrientation) -> Int {
    switch orientation {
    case .portrait: 1
    case .landscapeLeft: 2
    case .portraitUpsideDown: 3
    default: 0
    }
}
#endif
