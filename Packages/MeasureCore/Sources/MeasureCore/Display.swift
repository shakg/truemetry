import Foundation

/// Maps sensor pixels (landscape, as ARKit captures) to upright display pixels by
/// clockwise quarter turns. All maths stays in sensor pixels; only the UI uses this.
public struct DisplayRotation: Equatable, Sendable {
    /// Clockwise quarter turns, 0...3.
    public let quarterTurns: Int
    public let sensorSize: Vec2

    public init(quarterTurns: Int, sensorSize: Vec2) {
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.sensorSize = sensorSize
    }

    /// Size of the upright image.
    public var displaySize: Vec2 {
        quarterTurns % 2 == 0 ? sensorSize : Vec2(sensorSize.y, sensorSize.x)
    }

    public func toDisplay(_ p: Vec2) -> Vec2 {
        var q = p, size = sensorSize
        for _ in 0..<quarterTurns {
            // One clockwise turn of a w×h image: (x, y) -> (h - y, x), new size h×w.
            q = Vec2(size.y - q.y, q.x)
            size = Vec2(size.y, size.x)
        }
        return q
    }

    public func toSensor(_ p: Vec2) -> Vec2 {
        var q = p, size = displaySize
        for _ in 0..<quarterTurns {
            // Inverse of one clockwise turn: (u, v) in w×h -> (v, w - u), new size h×w.
            q = Vec2(q.y, size.x - q.x)
            size = Vec2(size.y, size.x)
        }
        return q
    }
}

public enum Projection {
    /// Projects a world polygon into sensor pixels, clipping it against a near plane
    /// in front of the camera first. Returns an empty array when nothing is visible.
    public static func polygon(_ world: [Vec3], camera: CameraModel, near: Double = 0.05) -> [Vec2] {
        let cam = world.map { camera.worldToCamera.transformPoint($0) }
        return clipNear(cam, near: near).compactMap { camera.intrinsics.pixel(ofCameraPoint: $0) }
    }

    /// Projects a world segment into sensor pixels, clipped to the near plane.
    public static func segment(_ a: Vec3, _ b: Vec3, camera: CameraModel, near: Double = 0.05) -> (Vec2, Vec2)? {
        var p = camera.worldToCamera.transformPoint(a), q = camera.worldToCamera.transformPoint(b)
        // In front means z < -near.
        let inP = p.z < -near, inQ = q.z < -near
        if !inP && !inQ { return nil }
        if !inP { p = crossing(q, p, near) }
        if !inQ { q = crossing(p, q, near) }
        guard let pa = camera.intrinsics.pixel(ofCameraPoint: p),
              let pb = camera.intrinsics.pixel(ofCameraPoint: q) else { return nil }
        return (pa, pb)
    }

    /// Sutherland–Hodgman clip of a camera-space polygon to z <= -near.
    static func clipNear(_ poly: [Vec3], near: Double) -> [Vec3] {
        guard !poly.isEmpty else { return [] }
        var out: [Vec3] = []
        for i in poly.indices {
            let cur = poly[i], next = poly[(i + 1) % poly.count]
            let inCur = cur.z <= -near, inNext = next.z <= -near
            if inCur { out.append(cur) }
            if inCur != inNext { out.append(crossing(cur, next, near)) }
        }
        return out
    }

    private static func crossing(_ a: Vec3, _ b: Vec3, _ near: Double) -> Vec3 {
        let t = (-near - a.z) / (b.z - a.z)
        return a + (b - a) * t
    }
}
