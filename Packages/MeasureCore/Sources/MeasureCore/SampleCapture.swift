import Foundation

/// A synthetic room-corner capture with known geometry: floor, back wall, left wall
/// and an 80 × 60 cm picture frame on the back wall. Used for Simulator runs, previews,
/// screenshots and tests, since ARKit does not run in the Simulator.
public enum SampleCapture {
    public enum Shade: String, Sendable {
        case floor, backWall, leftWall, frame
    }

    public struct Face: Sendable {
        public var world: [Vec3]
        public var shade: Shade
    }

    public struct Scene: Sendable {
        public var bundle: CaptureBundle
        /// Faces back to front, for painting the photo.
        public var faces: [Face]
        /// Floor tile lines.
        public var lines: [(Vec3, Vec3)]
        /// Corners of the frame: top-left, top-right, bottom-right, bottom-left.
        public var frameCorners: [Vec3]
        /// Where the back wall, left wall and floor meet.
        public var roomCorner: Vec3
    }

    public static let photoSize = Vec2(1920, 1440)
    public static let frameWidth = 0.8
    public static let frameHeight = 0.6

    /// - Parameter withDepth: adds a 256×192 LiDAR depth map and makes the capture
    ///   Precision tier; otherwise it is Surface tier with planes only.
    public static func roomCorner(withDepth: Bool, id: UUID = UUID(), createdAt: Date = Date()) -> Scene {
        let floor = anchor(center: Vec3(0.25, 0, -1), x: Vec3(1, 0, 0), normal: Vec3(0, 1, 0),
                           extent: Vec2(3.5, 4), classification: "floor", alignment: .horizontal)
        let back = anchor(center: Vec3(0.25, 1.25, -3), x: Vec3(1, 0, 0), normal: Vec3(0, 0, 1),
                          extent: Vec2(3.5, 2.5), classification: "wall", alignment: .vertical)
        let left = anchor(center: Vec3(-1.5, 1.25, -1), x: Vec3(0, 0, -1), normal: Vec3(1, 0, 0),
                          extent: Vec2(4, 2.5), classification: "wall", alignment: .vertical)
        let planes = [floor, back, left]

        let camera = portraitCamera(at: Vec3(0.3, 1.35, 0.8), lookingAt: Vec3(-0.2, 0.82, -3))
        var meta = CaptureMeta(
            id: id, deviceModel: "Sample", tier: withDepth ? .precision : .surface, createdAt: createdAt,
            imageSize: photoSize, intrinsics: camera.intrinsics.matrix, cameraTransform: camera.cameraToWorld,
            trackingState: "normal", displayRotation: 1
        )
        let depth = withDepth ? renderDepth(camera: camera, planes: planes.map(\.plane)) : nil
        meta.depthSize = depth?.size

        let fx0 = 0.2, fy0 = 1.0, fz = -2.999
        let frame = [Vec3(fx0, fy0 + frameHeight, fz), Vec3(fx0 + frameWidth, fy0 + frameHeight, fz),
                     Vec3(fx0 + frameWidth, fy0, fz), Vec3(fx0, fy0, fz)]
        let faces = [
            Face(world: [Vec3(-1.5, 0, -3), Vec3(2, 0, -3), Vec3(2, 2.5, -3), Vec3(-1.5, 2.5, -3)], shade: .backWall),
            Face(world: [Vec3(-1.5, 0, 1), Vec3(-1.5, 0, -3), Vec3(-1.5, 2.5, -3), Vec3(-1.5, 2.5, 1)], shade: .leftWall),
            Face(world: [Vec3(-1.5, 0, 1), Vec3(2, 0, 1), Vec3(2, 0, -3), Vec3(-1.5, 0, -3)], shade: .floor),
            Face(world: frame, shade: .frame),
        ]
        var lines: [(Vec3, Vec3)] = []
        for x in stride(from: -1.0, through: 2.0, by: 0.5) { lines.append((Vec3(x, 0, 1), Vec3(x, 0, -3))) }
        for z in stride(from: 0.5, through: -2.5, by: -0.5) { lines.append((Vec3(-1.5, 0, z), Vec3(2, 0, z))) }

        return Scene(bundle: CaptureBundle(meta: meta, planes: planes, depth: depth),
                     faces: faces, lines: lines, frameCorners: frame, roomCorner: Vec3(-1.5, 0, -3))
    }

    /// Camera held in portrait: sensor +x points down in the world and sensor +y to the
    /// right, so the photo needs one clockwise quarter turn to be upright.
    public static func portraitCamera(at position: Vec3, lookingAt target: Vec3) -> CameraModel {
        let forward = (target - position).normalized()!
        let right = forward.cross(Vec3(0, 1, 0)).normalized()!
        let up = right.cross(forward)
        let pose = Matrix4(rotation: Matrix3(columns: -up, right, -forward), translation: position)
        let k = CameraIntrinsics(fx: 1450, fy: 1450, cx: photoSize.x / 2, cy: photoSize.y / 2, imageSize: photoSize)
        return CameraModel(intrinsics: k, cameraToWorld: pose)!
    }

    static func anchor(center: Vec3, x: Vec3, normal: Vec3, extent: Vec2, classification: String,
                       alignment: PlaneAlignment) -> SurfacePlane {
        let z = x.cross(normal)
        return SurfacePlane(alignment: alignment, classification: classification,
                            transform: Matrix4(rotation: Matrix3(columns: x, normal, z), translation: center),
                            extent: extent)
    }

    /// Z-depth of the nearest plane per depth pixel, high confidence up to 5 m.
    static func renderDepth(camera: CameraModel, planes: [Plane], width: Int = 256, height: Int = 192) -> DepthMap {
        let dCam = CameraModel(intrinsics: camera.intrinsics.scaled(to: Vec2(Double(width), Double(height))),
                               cameraToWorld: camera.cameraToWorld)!
        var depth = [Float](repeating: 0, count: width * height)
        var conf = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let ray = dCam.ray(throughPixel: Vec2(Double(x) + 0.5, Double(y) + 0.5))
                guard let hit = planes.compactMap({ ray.intersect($0) }).min(by: { $0.t < $1.t }) else { continue }
                let z = dCam.zDepth(of: hit.point)
                guard z < 5 else { continue }
                depth[y * width + x] = Float(z)
                conf[y * width + x] = DepthConfidence.high.rawValue
            }
        }
        return DepthMap(width: width, height: height, depth: depth, confidence: conf)
    }
}
