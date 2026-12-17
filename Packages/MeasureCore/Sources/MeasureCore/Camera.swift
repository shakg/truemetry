import Foundation

/// Pinhole intrinsics in the sensor's landscape pixel space (origin top-left, x right, y down).
public struct CameraIntrinsics: Equatable, Sendable, Codable {
    public var fx: Double
    public var fy: Double
    public var cx: Double
    public var cy: Double
    /// Image size in pixels the intrinsics refer to (width, height).
    public var imageSize: Vec2

    public init(fx: Double, fy: Double, cx: Double, cy: Double, imageSize: Vec2) {
        self.fx = fx
        self.fy = fy
        self.cx = cx
        self.cy = cy
        self.imageSize = imageSize
    }

    /// From ARKit's column-major 3x3 matrix: fx = [0][0], fy = [1][1], cx = [2][0], cy = [2][1].
    public init(matrix m: Matrix3, imageSize: Vec2) {
        self.init(fx: m.c0.x, fy: m.c1.y, cx: m.c2.x, cy: m.c2.y, imageSize: imageSize)
    }

    public var matrix: Matrix3 {
        Matrix3(columns: Vec3(fx, 0, 0), Vec3(0, fy, 0), Vec3(cx, cy, 1))
    }

    /// The same camera at another resolution with the same field of view
    /// (e.g. the 256x192 depth map of a 4032x3024 photo).
    public func scaled(to size: Vec2) -> CameraIntrinsics {
        let sx = size.x / imageSize.x, sy = size.y / imageSize.y
        return CameraIntrinsics(fx: fx * sx, fy: fy * sy, cx: cx * sx, cy: cy * sy, imageSize: size)
    }

    public func contains(pixel p: Vec2) -> Bool {
        p.x >= 0 && p.y >= 0 && p.x <= imageSize.x && p.y <= imageSize.y
    }

    /// Direction in ARKit camera axes (x right, y up, z backward) with z = -1.
    public func cameraDirection(pixel p: Vec2) -> Vec3 {
        Vec3((p.x - cx) / fx, -(p.y - cy) / fy, -1)
    }

    /// Pixel of a camera-space point; nil when the point is not in front of the camera.
    public func pixel(ofCameraPoint q: Vec3) -> Vec2? {
        guard q.z < -1e-9 else { return nil }
        let depth = -q.z
        return Vec2(cx + fx * q.x / depth, cy - fy * q.y / depth)
    }
}

/// A posed camera: intrinsics plus camera-to-world transform (ARKit `ARCamera.transform`).
public struct CameraModel: Equatable, Sendable {
    public var intrinsics: CameraIntrinsics
    public var cameraToWorld: Matrix4
    public let worldToCamera: Matrix4

    public init?(intrinsics: CameraIntrinsics, cameraToWorld: Matrix4) {
        guard let inv = cameraToWorld.inverse else { return nil }
        self.intrinsics = intrinsics
        self.cameraToWorld = cameraToWorld
        self.worldToCamera = inv
    }

    public var position: Vec3 { cameraToWorld.translation }

    /// World ray through a pixel centre.
    public func ray(throughPixel p: Vec2) -> Ray {
        let dir = cameraToWorld.transformDirection(intrinsics.cameraDirection(pixel: p))
        // Direction is never zero: z component is -1 before a non-singular rotation.
        return Ray(origin: position, direction: dir)!
    }

    /// World point to pixel, for drawing saved points. Nil when behind the camera.
    public func project(_ world: Vec3) -> Vec2? {
        intrinsics.pixel(ofCameraPoint: worldToCamera.transformPoint(world))
    }

    /// Depth along the camera's viewing axis (what ARKit depth maps store).
    public func zDepth(of world: Vec3) -> Double {
        -worldToCamera.transformPoint(world).z
    }

    /// World point for a pixel at a given z-depth.
    public func unproject(pixel p: Vec2, zDepth d: Double) -> Vec3 {
        cameraToWorld.transformPoint(intrinsics.cameraDirection(pixel: p) * d)
    }
}
