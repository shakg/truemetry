import Foundation

public enum PlaneAlignment: String, Codable, Sendable {
    case horizontal
    case vertical
    /// iOS 16+ "any" alignment.
    case any
}

/// A saved ARKit plane anchor. In the anchor's local frame the plane is y = 0 with
/// normal +y; `extent` and `boundary` are in local x, z.
public struct SurfacePlane: Equatable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var alignment: PlaneAlignment
    /// ARKit classification name, e.g. "floor", "wall", "table", "none".
    public var classification: String
    /// Anchor-to-world transform.
    public var transform: Matrix4
    /// Rectangle size (local x width, local z length), centred at `extentCenter`.
    public var extent: Vec2
    public var extentCenter: Vec2
    /// Boundary polygon (local x, z), in order. Empty means use the extent rectangle.
    public var boundary: [Vec2]

    public init(
        id: UUID = UUID(),
        alignment: PlaneAlignment,
        classification: String = "none",
        transform: Matrix4,
        extent: Vec2,
        extentCenter: Vec2 = .zero,
        boundary: [Vec2] = []
    ) {
        self.id = id
        self.alignment = alignment
        self.classification = classification
        self.transform = transform
        self.extent = extent
        self.extentCenter = extentCenter
        self.boundary = boundary
    }

    public var plane: Plane {
        // Rigid anchor transforms have a unit y column; fall back to +y if degenerate.
        Plane(point: transform.translation, normal: transform.transformDirection(Vec3(0, 1, 0)))
            ?? Plane(point: transform.translation, normal: Vec3(0, 1, 0))!
    }

    /// Polygon used for the inside test: the boundary, or the extent rectangle.
    public var polygon: [Vec2] {
        if boundary.count >= 3 { return boundary }
        let h = extent / 2, c = extentCenter
        return [
            Vec2(c.x - h.x, c.y - h.y), Vec2(c.x + h.x, c.y - h.y),
            Vec2(c.x + h.x, c.y + h.y), Vec2(c.x - h.x, c.y + h.y),
        ]
    }

    /// World point to local (x, z) on the plane.
    public func localXZ(of world: Vec3) -> Vec2? {
        guard let inv = transform.inverse else { return nil }
        let l = inv.transformPoint(world)
        return Vec2(l.x, l.z)
    }

    /// True when the projection of `world` lies inside the polygon or within `margin` metres of it.
    public func contains(_ world: Vec3, margin: Double) -> Bool {
        guard let p = localXZ(of: world) else { return false }
        return Polygon2.contains(polygon, p) || Polygon2.distance(polygon, p) <= margin
    }

    enum CodingKeys: String, CodingKey {
        case id, alignment, classification, transform, extent, extentCenter, boundary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        alignment = try c.decode(PlaneAlignment.self, forKey: .alignment)
        classification = try c.decodeIfPresent(String.self, forKey: .classification) ?? "none"
        transform = try c.decode(Matrix4.self, forKey: .transform)
        extent = try Self.decodeVec2(c, .extent)
        extentCenter = try c.contains(.extentCenter) ? Self.decodeVec2(c, .extentCenter) : .zero
        let raw = try c.decodeIfPresent([[Double]].self, forKey: .boundary) ?? []
        boundary = try raw.map {
            guard $0.count == 2 else {
                throw DecodingError.dataCorruptedError(forKey: .boundary, in: c, debugDescription: "Boundary points are [x, z]")
            }
            return Vec2($0[0], $0[1])
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(alignment, forKey: .alignment)
        try c.encode(classification, forKey: .classification)
        try c.encode(transform, forKey: .transform)
        try c.encode([extent.x, extent.y], forKey: .extent)
        try c.encode([extentCenter.x, extentCenter.y], forKey: .extentCenter)
        try c.encode(boundary.map { [$0.x, $0.y] }, forKey: .boundary)
    }

    private static func decodeVec2(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> Vec2 {
        let a = try c.decode([Double].self, forKey: key)
        guard a.count == 2 else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Expected [x, z]")
        }
        return Vec2(a[0], a[1])
    }
}

/// 2D polygon helpers. Polygons are vertex lists, implicitly closed.
public enum Polygon2 {
    /// Even-odd point-in-polygon test. Works for convex and concave simple polygons.
    public static func contains(_ poly: [Vec2], _ p: Vec2) -> Bool {
        guard poly.count >= 3 else { return false }
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y) {
                let xCross = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < xCross { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    /// Distance from `p` to the polygon's outline.
    public static func distance(_ poly: [Vec2], _ p: Vec2) -> Double {
        guard !poly.isEmpty else { return .infinity }
        guard poly.count > 1 else { return (p - poly[0]).norm }
        var best = Double.infinity
        for i in 0..<poly.count {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            best = min(best, segmentDistance(p, a, b))
        }
        return best
    }

    public static func segmentDistance(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let ab = b - a
        let len2 = ab.dot(ab)
        let t = len2 > 0 ? max(0, min(1, (p - a).dot(ab) / len2)) : 0
        return (p - (a + ab * t)).norm
    }

    /// Signed area (positive when counter-clockwise in x-right, y-up axes).
    public static func signedArea(_ poly: [Vec2]) -> Double {
        guard poly.count >= 3 else { return 0 }
        var s = 0.0
        for i in 0..<poly.count {
            s += poly[i].cross(poly[(i + 1) % poly.count])
        }
        return s / 2
    }
}

/// Ray hit on a saved surface.
public struct SurfaceHit: Equatable, Sendable {
    public var planeID: UUID
    public var point: Vec3
    public var normal: Vec3
    /// Distance from the ray origin (camera) in metres.
    public var distance: Double
}

public enum SurfaceHitTester {
    /// Default margin around a plane's boundary in which hits are accepted (PRD: 5 cm).
    public static let defaultMargin = 0.05

    /// Nearest hit among `planes` whose boundary (plus margin) contains the hit.
    public static func hit(_ ray: Ray, planes: [SurfacePlane], margin: Double = defaultMargin) -> SurfaceHit? {
        var best: SurfaceHit?
        for sp in planes {
            let plane = sp.plane
            guard let h = ray.intersect(plane), sp.contains(h.point, margin: margin) else { continue }
            if best == nil || h.t < best!.distance {
                best = SurfaceHit(planeID: sp.id, point: h.point, normal: plane.normal, distance: h.t)
            }
        }
        return best
    }
}
