import Foundation
#if canImport(simd)
import simd
#endif

// MeasureCore keeps its maths on the standard library's SIMD types and the small matrix
// types below, so the package builds and tests on any Swift platform. Conversions to and
// from Apple's simd matrices sit behind `canImport(simd)`.
//
// World frame: ARKit's. Metres, right-handed, y up (gravity is -y).

public typealias Vec2 = SIMD2<Double>
public typealias Vec3 = SIMD3<Double>
public typealias Vec4 = SIMD4<Double>

extension SIMD3 where Scalar == Double {
    @inlinable public func dot(_ other: Vec3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    @inlinable public func cross(_ other: Vec3) -> Vec3 {
        Vec3(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }

    @inlinable public var norm: Double { dot(self).squareRoot() }

    /// Unit vector in the same direction; nil for a (near) zero vector.
    @inlinable public func normalized() -> Vec3? {
        let n = norm
        return n > 1e-12 ? self / n : nil
    }

    /// Any unit vector perpendicular to this one (which must be non-zero).
    public func anyPerpendicular() -> Vec3 {
        let helper: Vec3 = abs(x) < 0.9 ? Vec3(1, 0, 0) : Vec3(0, 1, 0)
        return cross(helper).normalized() ?? Vec3(0, 0, 1)
    }
}

extension SIMD2 where Scalar == Double {
    @inlinable public func dot(_ other: Vec2) -> Double { x * other.x + y * other.y }
    @inlinable public var norm: Double { dot(self).squareRoot() }
    /// z component of the 3D cross product of (x, y, 0) vectors.
    @inlinable public func cross(_ other: Vec2) -> Double { x * other.y - y * other.x }
}

// MARK: - Matrices

/// Column-major 3x3 matrix of Doubles.
public struct Matrix3: Equatable, Sendable {
    public var c0: Vec3
    public var c1: Vec3
    public var c2: Vec3

    public init(columns c0: Vec3, _ c1: Vec3, _ c2: Vec3) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
    }

    public init(rows r0: Vec3, _ r1: Vec3, _ r2: Vec3) {
        self.init(columns: Vec3(r0.x, r1.x, r2.x), Vec3(r0.y, r1.y, r2.y), Vec3(r0.z, r1.z, r2.z))
    }

    public static let identity = Matrix3(columns: Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1))

    public subscript(column: Int, row: Int) -> Double {
        let c = column == 0 ? c0 : column == 1 ? c1 : c2
        return c[row]
    }

    public var transpose: Matrix3 { Matrix3(rows: c0, c1, c2) }

    public var determinant: Double { c0.dot(c1.cross(c2)) }

    /// Inverse, or nil when the matrix is (near) singular.
    public var inverse: Matrix3? {
        let det = determinant
        guard abs(det) > 1e-15 else { return nil }
        // Rows of the inverse are the cross products of the columns, divided by det.
        return Matrix3(rows: c1.cross(c2) / det, c2.cross(c0) / det, c0.cross(c1) / det)
    }

    public static func * (m: Matrix3, v: Vec3) -> Vec3 {
        m.c0 * v.x + m.c1 * v.y + m.c2 * v.z
    }

    public static func * (a: Matrix3, b: Matrix3) -> Matrix3 {
        Matrix3(columns: a * b.c0, a * b.c1, a * b.c2)
    }
}

/// Column-major 4x4 affine transform of Doubles (bottom row 0 0 0 1 for rigid transforms).
public struct Matrix4: Equatable, Sendable {
    public var c0: Vec4
    public var c1: Vec4
    public var c2: Vec4
    public var c3: Vec4

    public init(columns c0: Vec4, _ c1: Vec4, _ c2: Vec4, _ c3: Vec4) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }

    /// Rigid transform from a rotation and a translation.
    public init(rotation r: Matrix3, translation t: Vec3) {
        self.init(
            columns: Vec4(r.c0, 0), Vec4(r.c1, 0), Vec4(r.c2, 0), Vec4(t, 1)
        )
    }

    public static let identity = Matrix4(rotation: .identity, translation: .zero)

    /// Rotation about a unit axis by `angle` radians, plus a translation.
    public init(axis: Vec3, angle: Double, translation: Vec3 = .zero) {
        let a = axis.normalized() ?? Vec3(0, 1, 0)
        let c = cos(angle), s = sin(angle), t = 1 - c
        let r = Matrix3(
            rows: Vec3(t * a.x * a.x + c, t * a.x * a.y - s * a.z, t * a.x * a.z + s * a.y),
            Vec3(t * a.x * a.y + s * a.z, t * a.y * a.y + c, t * a.y * a.z - s * a.x),
            Vec3(t * a.x * a.z - s * a.y, t * a.y * a.z + s * a.x, t * a.z * a.z + c)
        )
        self.init(rotation: r, translation: translation)
    }

    public var rotation: Matrix3 {
        Matrix3(columns: Vec3(c0.x, c0.y, c0.z), Vec3(c1.x, c1.y, c1.z), Vec3(c2.x, c2.y, c2.z))
    }

    public var translation: Vec3 { Vec3(c3.x, c3.y, c3.z) }

    public func transformPoint(_ p: Vec3) -> Vec3 { rotation * p + translation }

    public func transformDirection(_ d: Vec3) -> Vec3 { rotation * d }

    /// Inverse of the affine part. Nil when the linear part is singular.
    public var inverse: Matrix4? {
        guard let rInv = rotation.inverse else { return nil }
        return Matrix4(rotation: rInv, translation: -(rInv * translation))
    }

    public static func * (a: Matrix4, b: Matrix4) -> Matrix4 {
        Matrix4(rotation: a.rotation * b.rotation, translation: a.transformPoint(b.translation))
    }

    /// Columns as arrays, for JSON (column-major).
    public var columnArrays: [[Double]] {
        [c0, c1, c2, c3].map { [$0.x, $0.y, $0.z, $0.w] }
    }

    public init?(columnArrays a: [[Double]]) {
        guard a.count == 4, a.allSatisfy({ $0.count == 4 }) else { return nil }
        let v = a.map { Vec4($0[0], $0[1], $0[2], $0[3]) }
        self.init(columns: v[0], v[1], v[2], v[3])
    }
}

extension Matrix3 {
    public var columnArrays: [[Double]] { [c0, c1, c2].map { [$0.x, $0.y, $0.z] } }

    public init?(columnArrays a: [[Double]]) {
        guard a.count == 3, a.allSatisfy({ $0.count == 3 }) else { return nil }
        let v = a.map { Vec3($0[0], $0[1], $0[2]) }
        self.init(columns: v[0], v[1], v[2])
    }
}

extension Matrix3: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let m = Matrix3(columnArrays: try c.decode([[Double]].self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Expected 3 columns of 3 numbers")
        }
        self = m
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(columnArrays)
    }
}

extension Matrix4: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let m = Matrix4(columnArrays: try c.decode([[Double]].self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Expected 4 columns of 4 numbers")
        }
        self = m
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(columnArrays)
    }
}

#if canImport(simd)
extension Matrix3 {
    public init(_ m: simd_float3x3) {
        self.init(
            columns: Vec3(Double(m.columns.0.x), Double(m.columns.0.y), Double(m.columns.0.z)),
            Vec3(Double(m.columns.1.x), Double(m.columns.1.y), Double(m.columns.1.z)),
            Vec3(Double(m.columns.2.x), Double(m.columns.2.y), Double(m.columns.2.z))
        )
    }
}

extension Matrix4 {
    public init(_ m: simd_float4x4) {
        func d(_ v: SIMD4<Float>) -> Vec4 { Vec4(Double(v.x), Double(v.y), Double(v.z), Double(v.w)) }
        self.init(columns: d(m.columns.0), d(m.columns.1), d(m.columns.2), d(m.columns.3))
    }

    public var simdFloat: simd_float4x4 {
        func f(_ v: Vec4) -> SIMD4<Float> { SIMD4<Float>(Float(v.x), Float(v.y), Float(v.z), Float(v.w)) }
        return simd_float4x4(f(c0), f(c1), f(c2), f(c3))
    }
}
#endif

// MARK: - Primitives

/// Half-line from `origin` along unit `direction`.
public struct Ray: Equatable, Sendable {
    public var origin: Vec3
    public var direction: Vec3

    /// Returns nil when `direction` is zero.
    public init?(origin: Vec3, direction: Vec3) {
        guard let d = direction.normalized() else { return nil }
        self.origin = origin
        self.direction = d
    }

    public func point(at t: Double) -> Vec3 { origin + direction * t }

    /// Parameter of the point on the ray closest to `p` (may be negative).
    public func parameter(closestTo p: Vec3) -> Double { (p - origin).dot(direction) }
}

/// Infinite plane through `point` with unit `normal`.
public struct Plane: Equatable, Sendable {
    public var point: Vec3
    public var normal: Vec3

    public init?(point: Vec3, normal: Vec3) {
        guard let n = normal.normalized() else { return nil }
        self.point = point
        self.normal = n
    }

    /// Plane through three points; nil if they are collinear.
    public init?(_ a: Vec3, _ b: Vec3, _ c: Vec3) {
        self.init(point: a, normal: (b - a).cross(c - a))
    }

    /// Plane n·x = d form offset.
    public var offset: Double { normal.dot(point) }

    /// Signed distance, positive on the normal side.
    public func signedDistance(to p: Vec3) -> Double { normal.dot(p - point) }

    public func project(_ p: Vec3) -> Vec3 { p - normal * signedDistance(to: p) }

    public var flipped: Plane { Plane(point: point, normal: -normal)! }

    /// Angle between the two planes' normals' lines, 0...π/2 radians.
    public func angle(to other: Plane) -> Double {
        let c = min(1, abs(normal.dot(other.normal)))
        return acos(c)
    }
}

/// Infinite line through `point` along unit `direction`.
public struct Line3: Equatable, Sendable {
    public var point: Vec3
    public var direction: Vec3

    public init?(point: Vec3, direction: Vec3) {
        guard let d = direction.normalized() else { return nil }
        self.point = point
        self.direction = d
    }

    public func closestPoint(to p: Vec3) -> Vec3 { point + direction * (p - point).dot(direction) }

    public func distance(to p: Vec3) -> Double { (p - closestPoint(to: p)).norm }
}

/// Result of intersecting a ray with a plane.
public struct RayHit: Equatable, Sendable {
    /// Distance along the ray (metres, since ray directions are unit).
    public var t: Double
    public var point: Vec3
}

extension Ray {
    /// Intersection with a plane in front of the ray origin. Nil when the ray is parallel
    /// to the plane (within `parallelTolerance` of cos angle) or the plane is behind.
    public func intersect(_ plane: Plane, parallelTolerance: Double = 1e-6) -> RayHit? {
        let denom = plane.normal.dot(direction)
        guard abs(denom) > parallelTolerance else { return nil }
        let t = plane.normal.dot(plane.point - origin) / denom
        guard t > 0 else { return nil }
        return RayHit(t: t, point: point(at: t))
    }

    /// Point on `line` closest to this ray, for snapping a tap to an edge.
    /// Nil when the ray and line are parallel.
    public func closestPoint(on line: Line3) -> Vec3? {
        // Minimise |o + s d - (p + u e)| over s, u.
        let w = origin - line.point
        let b = direction.dot(line.direction)
        let denom = 1 - b * b
        guard denom > 1e-12 else { return nil }
        let d = direction.dot(w), e = line.direction.dot(w)
        let u = (e - b * d) / denom
        return line.point + line.direction * u
    }
}
