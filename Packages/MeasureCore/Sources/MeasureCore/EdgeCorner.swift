import Foundation

/// Edges (two planes) and corners (three planes) from plane intersections (PRD MEA-3).
public enum EdgeCornerSolver {
    /// Planes closer than this angle (radians) to parallel give no edge or corner.
    public static let defaultMinAngle = 10.0 * .pi / 180

    /// Intersection line of two planes; nil when they are within `minAngle` of parallel.
    public static func edge(_ a: Plane, _ b: Plane, minAngle: Double = defaultMinAngle) -> Line3? {
        let dir = a.normal.cross(b.normal)
        guard dir.norm >= sin(minAngle) else { return nil }
        // Point on both planes nearest a.point: x = a.point + s·n_a + t·n_b, with
        // n_a·x = n_a·a.point and n_b·x = b.offset.
        let na = a.normal, nb = b.normal
        let rb = b.offset - nb.dot(a.point)
        let k = na.dot(nb)
        let det = 1 - k * k
        return Line3(point: a.point + na * (-k * rb / det) + nb * (rb / det), direction: dir)
    }

    /// Point where three planes meet; nil when any pair is near-parallel or all three share a line.
    public static func corner(_ a: Plane, _ b: Plane, _ c: Plane, minAngle: Double = defaultMinAngle) -> Vec3? {
        let m = Matrix3(rows: a.normal, b.normal, c.normal)
        // |det| = volume spanned by the unit normals; small means two near-parallel planes
        // or three planes through a common line.
        guard abs(m.determinant) >= sin(minAngle) * sin(minAngle), let inv = m.inverse else { return nil }
        return inv * Vec3(a.offset, b.offset, c.offset)
    }

    /// Snap a tap ray to an edge: the point on the edge line nearest the ray.
    public static func snap(_ ray: Ray, to edge: Line3) -> Vec3? {
        ray.closestPoint(on: edge)
    }

    /// Angle between two surfaces as measured across the edge, in radians (0...π).
    /// Normals should point out of each surface toward the viewer; for a wall meeting a
    /// floor with both normals facing the room this gives π/2.
    public static func dihedralAngle(_ a: Plane, _ b: Plane) -> Double {
        let c = max(-1, min(1, a.normal.dot(b.normal)))
        return .pi - acos(c)
    }
}
