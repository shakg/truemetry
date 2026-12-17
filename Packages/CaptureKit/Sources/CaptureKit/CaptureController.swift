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

    /// Tool used for the next live measurement; changing it drops unfinished points.
    public var tool: MeasurementKind = .distance {
        didSet { if tool != oldValue { livePending = [] } }
    }
    /// What the centre of the screen hits now; nil when it hits no surface.
    public private(set) var reticle: ResolvedPoint?
    /// True when the reticle sits on an existing live point.
    public private(set) var reticleSnapped = false
    /// Why the centre can't be measured, in plain words.
    public private(set) var reticleRefusal: String?
    /// Points of the measurement being placed.
    public private(set) var livePending: [ResolvedPoint] = []
    /// Finished live measurements, in world coordinates of this session.
    public private(set) var liveMeasurements: [LiveMeasurement] = []
    /// Plain-words reason the last measurement could not be made; cleared by the next point.
    public private(set) var liveNotice: String?
    @ObservationIgnored private var lastRaycast: TimeInterval = 0
    @ObservationIgnored private var isRunning = false
    /// Snap radius around existing live points, in screen points.
    @ObservationIgnored public var snapRadius: CGFloat = 22
    /// Spirit level (MEA-8): no snapping, and on LiDAR the reticle normal comes from a
    /// plane fit to the depth map, since ARKit's own planes are always level or plumb.
    @ObservationIgnored public var levelMode = false {
        didSet { if levelMode { livePending = [] } }
    }
    /// Wider window than tapping uses: more samples give a steadier normal.
    @ObservationIgnored private let levelDepthTester: DepthHitTester = {
        var t = DepthHitTester()
        t.windowRadius = 10
        return t
    }()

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

    /// Starts the session once; later calls (e.g. a second onAppear) only resume it
    /// without resetting tracking, so live measurements keep their place.
    public func start() {
        guard ARWorldTrackingConfiguration.isSupported, !isRunning else { return }
        isRunning = true
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            config.frameSemantics.insert(.smoothedSceneDepth)
        }
        if let format = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            config.videoFormat = format
        }
        if hasRun {
            arView.session.run(config)
            return
        }
        hasRun = true
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    @ObservationIgnored private var hasRun = false

    public func pause() {
        guard isRunning else { return }
        isRunning = false
        arView.session.pause()
    }

    /// Adds the reticle point. Completes the measurement when the tool has all its
    /// points, or when an area is closed on its first point.
    /// - Returns: true when a point was added.
    @discardableResult
    public func addLivePoint() -> Bool {
        guard let p = reticle else { return false }
        liveNotice = nil
        if tool == .area, livePending.count >= 3, reticleSnapped, p.world == livePending[0].world {
            finishLive()
            return true
        }
        livePending.append(p)
        if let n = tool.fixedPointCount, livePending.count >= n { finishLive() }
        return true
    }

    /// True when the open measurement (polyline, area) has enough points to finish.
    public var canFinishLive: Bool {
        tool.fixedPointCount == nil && livePending.count >= tool.minPoints
    }

    /// Completes the pending points as a measurement of the current tool.
    public func finishLive() {
        let points = livePending
        livePending = []
        switch MeasurementCalculator.compute(tool, points: points) {
        case .success(let r):
            liveMeasurements.append(LiveMeasurement(kind: tool, points: points, result: r))
        case .failure(let reason):
            liveNotice = reason.message
        }
    }

    public func undoLive() {
        liveNotice = nil
        if !livePending.isEmpty { livePending.removeLast() } else if !liveMeasurements.isEmpty { liveMeasurements.removeLast() }
    }

    public func clearLive() {
        livePending = []
        liveMeasurements = []
        liveNotice = nil
    }

    /// The pending points plus the reticle, as they would be measured now.
    public var liveDraftPoints: [ResolvedPoint] {
        livePending + (reticle.map { [$0] } ?? [])
    }

    /// Running value of the measurement being placed, with the reticle as its next point.
    public var liveDraft: MeasurementResult? {
        var points = liveDraftPoints
        if let n = tool.fixedPointCount, points.count > n { points = Array(points.prefix(n)) }
        guard !livePending.isEmpty, points.count >= tool.minPoints else { return nil }
        return try? MeasurementCalculator.compute(tool, points: points).get()
    }

    /// Screen position of a world point in the AR view, nil when off screen or behind.
    public func project(_ world: Vec3) -> CGPoint? {
        let p = SIMD3<Float>(Float(world.x), Float(world.y), Float(world.z))
        guard let cam = arView.session.currentFrame?.camera else { return nil }
        let local = cam.transform.inverse * SIMD4<Float>(p, 1)
        guard local.z < 0 else { return nil }
        return arView.project(p)
    }

    /// Existing live point nearest the screen centre, within the snap radius.
    private func snapTarget(center: CGPoint) -> ResolvedPoint? {
        var best: (ResolvedPoint, CGFloat)?
        for p in livePending + liveMeasurements.flatMap(\.points) {
            guard let s = project(p.world) else { continue }
            let d = hypot(s.x - center.x, s.y - center.y)
            if d <= snapRadius, d < (best?.1 ?? .infinity) { best = (p, d) }
        }
        return best?.0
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
            reticleSnapped = false
            reticleRefusal = tier == .precision ? RefusalReason.noDepth.message : RefusalReason.noSurface.message
            return
        }
        let t = r.worldTransform
        let world = Vec3(Double(t.columns.3.x), Double(t.columns.3.y), Double(t.columns.3.z))
        var n = Vec3(Double(t.columns.1.x), Double(t.columns.1.y), Double(t.columns.1.z))
        if n.dot(camPos - world) < 0 { n = -n }
        let d = (world - camPos).norm
        let sigma = ErrorModel.forSource(source).sigma(cameraDistance: d)
        if levelMode {
            reticle = ResolvedPoint(world: world, source: source, sigma: sigma, cameraDistance: d,
                                    normal: tier == .precision ? depthNormal(frame) : n)
            reticleSnapped = false
            reticleRefusal = nil
            return
        }
        let hitPoint = ResolvedPoint(world: world, source: source, sigma: sigma, cameraDistance: d, normal: n)
        // Surface angles need the surface under the reticle, so they never snap to points.
        if tool != .surfaceAngle, let snap = snapTarget(center: center) {
            reticle = snap
            reticleSnapped = true
        } else {
            reticle = hitPoint
            reticleSnapped = false
        }
        reticleRefusal = nil
    }

    /// Normal of the surface at the image centre from a plane fit to LiDAR depth, facing
    /// the camera; nil when depth is missing or not flat there.
    private func depthNormal(_ frame: ARFrame) -> Vec3? {
        guard let depth = RawFrame.depth(of: frame), !depth.depth.isEmpty else { return nil }
        let size = Vec2(Double(frame.camera.imageResolution.width), Double(frame.camera.imageResolution.height))
        guard let camera = CameraModel(intrinsics: CameraIntrinsics(matrix: Matrix3(frame.camera.intrinsics), imageSize: size),
                                       cameraToWorld: Matrix4(frame.camera.transform)),
              case .success(let hit) = levelDepthTester.hit(pixel: size / 2, camera: camera, depth: depth)
        else { return nil }
        return hit.normal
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

    /// Runs every frame, so it only writes when something changed: each write to an
    /// observed property redraws the capture screen.
    private func updateTracking(_ camera: ARCamera) {
        let normal: Bool, message: String?
        switch camera.trackingState {
        case .normal:
            normal = true
            message = nil
        case .notAvailable:
            normal = false
            message = "Camera not ready"
        case .limited(let reason):
            normal = false
            message = switch reason {
            case .initializing: "Move the phone slowly"
            case .excessiveMotion: "Move slower"
            case .insufficientFeatures: "Point at something with more detail or light"
            case .relocalizing: "Hold still"
            @unknown default: "Move the phone slowly"
            }
        }
        if isTrackingNormal != normal { isTrackingNormal = normal }
        if trackingMessage != message { trackingMessage = message }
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
        // Round to 0.1 m so the indicator only redraws when its text changes.
        let shown = (d * 10).rounded() / 10
        let range: DepthRange = if !(d > 0) { .none } else if d < 0.5 { .tooClose(shown) } else if d > 3 { .tooFar(shown) } else { .good(shown) }
        if range != depthRange { depthRange = range }
    }
}

// The session delivers on the main queue (delegateQueue is nil); @preconcurrency makes
// the runtime check that instead of requiring Sendable ARFrame values.
extension CaptureController: @preconcurrency ARSessionDelegate {
    public func session(_ session: ARSession, didUpdate frame: ARFrame) {
        updateTracking(frame.camera)
        if tier == .precision { updateDepthRange(frame) }
        if isTrackingNormal { updateReticle(frame) } else if reticle != nil { reticle = nil }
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

/// A measurement made live in the AR view; saved with every photo taken in the session.
public struct LiveMeasurement: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public var kind: MeasurementKind
    public var points: [ResolvedPoint]
    public var result: MeasurementResult

    public var world: [Vec3] { points.map(\.world) }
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
