import Foundation

/// A circle in 3D: centre, radius and the unit normal of its plane.
public struct Circle3D: Equatable, Sendable {
    public var center: Vec3
    public var radius: Double
    public var normal: Vec3

    /// Circumcircle of 3 points; nil when they are (almost) on one line.
    public init?(through a: Vec3, _ b: Vec3, _ c: Vec3) {
        let u = b - a, v = c - a
        let n = u.cross(v)
        let n2 = n.dot(n)
        // |u x v| = |u||v| sin(angle): refuse when the points are nearly collinear.
        guard n2 > 1e-12 * u.dot(u) * v.dot(v), n2 > 1e-24, let unit = n.normalized() else { return nil }
        let offset = (n.cross(u) * v.dot(v) + v.cross(n) * u.dot(u)) / (2 * n2)
        center = a + offset
        radius = offset.norm
        normal = unit
    }

    /// `segments` points evenly spaced on the circle, starting nearest to `start` when given.
    public func outline(segments: Int = 64, start: Vec3? = nil) -> [Vec3] {
        let e1 = (start.flatMap { s -> Vec3? in
            let d = s - center
            return (d - normal * d.dot(normal)).normalized()
        }) ?? normal.anyPerpendicular()
        let e2 = normal.cross(e1)
        return (0..<max(3, segments)).map { i in
            let t = 2 * Double.pi * Double(i) / Double(max(3, segments))
            return center + (e1 * cos(t) + e2 * sin(t)) * radius
        }
    }
}

/// World geometry to draw for a measurement, shared by the live view, the editor and exports.
public struct MeasurementShape: Equatable, Sendable {
    /// Line through these world points.
    public var path: [Vec3]
    /// Join the last point back to the first (area, circle).
    public var closed: Bool
    /// Fill the closed path.
    public var filled: Bool
    /// Thin dashed helper line (height: from the second point to the vertical).
    public var guide: [Vec3]
    /// Where the value label goes, in world coordinates.
    public var labelAnchor: Vec3

    /// Shape for a finished or in-progress measurement. Returns nil when there are no points.
    public static func make(_ kind: MeasurementKind, points: [Vec3]) -> MeasurementShape? {
        guard let first = points.first else { return nil }
        let centroid = points.reduce(Vec3.zero, +) / Double(points.count)
        func middle(_ p: [Vec3]) -> Vec3 {
            guard p.count >= 2 else { return p[0] }
            let i = max(0, p.count / 2 - 1)
            return (p[i] + p[i + 1]) / 2
        }
        switch kind {
        case .height where points.count == 2:
            let top = Vec3(first.x, points[1].y, first.z)
            return MeasurementShape(path: [first, top], closed: false, filled: false,
                                    guide: [top, points[1]], labelAnchor: (first + top) / 2)
        case .circle where points.count == 3:
            guard let c = Circle3D(through: points[0], points[1], points[2]) else {
                return MeasurementShape(path: points, closed: false, filled: false, guide: [], labelAnchor: middle(points))
            }
            // The diameter through the first rim point shows what is measured.
            let far = c.center * 2 - points[0]
            return MeasurementShape(path: c.outline(start: points[0]), closed: true, filled: true,
                                    guide: [points[0], far], labelAnchor: c.center)
        case .area where points.count >= 3:
            return MeasurementShape(path: points, closed: true, filled: true, guide: [], labelAnchor: centroid)
        case .angle where points.count == 3:
            return MeasurementShape(path: points, closed: false, filled: false, guide: [], labelAnchor: points[1])
        default:
            return MeasurementShape(path: points, closed: false, filled: false, guide: [], labelAnchor: middle(points))
        }
    }
}

/// Zoom and pan of a picture fitted into a container (all in screen points).
/// `zoom` 1 shows the whole picture; `offset` moves its centre from the container's centre.
public struct Viewport: Equatable, Sendable {
    public var contentSize: Vec2
    public var containerSize: Vec2
    public var zoom: Double
    public var offset: Vec2
    public var maxZoom: Double

    public init(contentSize: Vec2, containerSize: Vec2, zoom: Double = 1, offset: Vec2 = .zero, maxZoom: Double = 10) {
        self.contentSize = contentSize
        self.containerSize = containerSize
        self.zoom = zoom
        self.offset = offset
        self.maxZoom = maxZoom
    }

    /// Screen points per content unit at zoom 1.
    public var fitScale: Double {
        guard contentSize.x > 0, contentSize.y > 0 else { return 1 }
        return min(containerSize.x / contentSize.x, containerSize.y / contentSize.y)
    }

    public var scale: Double { fitScale * zoom }

    /// Screen position of the content's top-left corner.
    public var origin: Vec2 { containerSize / 2 - contentSize * (scale / 2) + offset }

    public func toScreen(_ content: Vec2) -> Vec2 { origin + content * scale }
    public func toContent(_ screen: Vec2) -> Vec2 { (screen - origin) / scale }

    /// Zooms by `factor` keeping the content under `anchor` (screen) in place.
    public func zoomed(by factor: Double, anchor: Vec2) -> Viewport {
        var v = self
        v.zoom = min(max(zoom * factor, 1), maxZoom)
        let content = toContent(anchor)
        // Solve anchor = origin' + content * scale' for the new offset.
        v.offset = anchor - (containerSize / 2 - contentSize * (v.scale / 2)) - content * v.scale
        return v
    }

    public func panned(by delta: Vec2) -> Viewport {
        var v = self
        v.offset += delta
        return v
    }

    /// Keeps the picture covering the container where it is larger, centred where it is smaller.
    public func clamped() -> Viewport {
        var v = self
        v.zoom = min(max(zoom, 1), maxZoom)
        let size = contentSize * v.scale
        let mx = max(0, (size.x - containerSize.x) / 2), my = max(0, (size.y - containerSize.y) / 2)
        v.offset = Vec2(min(max(offset.x, -mx), mx), min(max(offset.y, -my), my))
        return v
    }
}
