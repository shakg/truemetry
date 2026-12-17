import Foundation

/// Turns photo taps into world points for one capture (PRD "Measurement maths" 1–3, 5).
public struct PointResolver: Sendable {
    public var camera: CameraModel
    public var planes: [SurfacePlane]
    public var depth: DepthMap?
    public var surfaceModel: ErrorModel = .surface
    public var lidarModel: ErrorModel = .lidar
    public var depthTester = DepthHitTester()
    public var surfaceMargin = SurfaceHitTester.defaultMargin

    public init(camera: CameraModel, planes: [SurfacePlane], depth: DepthMap? = nil) {
        self.camera = camera
        self.planes = planes
        self.depth = depth
    }

    /// LiDAR depth first when present, then saved surfaces. Refuses with a reason otherwise.
    public func resolve(pixel: Vec2) -> Result<ResolvedPoint, RefusalReason> {
        guard camera.intrinsics.contains(pixel: pixel) else { return .failure(.outsideImage) }

        if let depth, case .success(let h) = depthTester.hit(pixel: pixel, camera: camera, depth: depth) {
            let sigma = lidarModel.sigma(cameraDistance: h.distance, fitRMS: h.fitRMS, bilinear: h.method == .bilinear)
            return .success(ResolvedPoint(world: h.point, source: .lidar, sigma: sigma,
                                          cameraDistance: h.distance, normal: h.normal))
        }

        let ray = camera.ray(throughPixel: pixel)
        if let h = SurfaceHitTester.hit(ray, planes: planes, margin: surfaceMargin) {
            let sigma = surfaceModel.sigma(cameraDistance: h.distance)
            // Saved anchors keep ARKit's +y normal; turn it toward the camera.
            let n = h.normal.dot(camera.position - h.point) < 0 ? -h.normal : h.normal
            return .success(ResolvedPoint(world: h.point, source: .surface, sigma: sigma,
                                          cameraDistance: h.distance, normal: n, planeID: h.planeID))
        }
        return .failure(depth == nil ? .noSurface : .noDepth)
    }

    /// Edge between two saved surfaces, for snapping (Surface mode edges).
    public func edge(between a: UUID, and b: UUID) -> Line3? {
        guard let pa = planes.first(where: { $0.id == a }), let pb = planes.first(where: { $0.id == b }) else { return nil }
        return EdgeCornerSolver.edge(pa.plane, pb.plane)
    }
}
