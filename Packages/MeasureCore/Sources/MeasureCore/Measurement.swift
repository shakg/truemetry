import Foundation

/// A tap resolved to a world point, with where it came from and its error.
public struct ResolvedPoint: Equatable, Sendable {
    public var world: Vec3
    public var source: MeasurementSource
    /// One-sigma error (metres).
    public var sigma: Double
    public var cameraDistance: Double
    public var normal: Vec3?
    /// Plane the point lies on, when it came from a saved surface.
    public var planeID: UUID?

    public init(world: Vec3, source: MeasurementSource, sigma: Double, cameraDistance: Double,
                normal: Vec3? = nil, planeID: UUID? = nil) {
        self.world = world
        self.source = source
        self.sigma = sigma
        self.cameraDistance = cameraDistance
        self.normal = normal
        self.planeID = planeID
    }
}

/// Why a tap could not be turned into a point (PRD MEA-5: refuse, never guess).
public enum RefusalReason: String, Error, Sendable, Codable {
    case outsideImage
    /// Surface mode: the ray hits no saved surface.
    case noSurface
    /// Precision mode: no valid depth and no saved surface at the pixel.
    case noDepth
    case tooFewPoints
    case pointsNotOnOnePlane
    /// Angle between surfaces: a tapped point has no surface orientation.
    case noSurfaceNormal
    /// Circle: the 3 rim points lie (almost) on one line.
    case pointsInLine

    /// Plain-words reason for the "Can't measure here" message.
    public var message: String {
        switch self {
        case .outsideImage: "This point is outside the photo."
        case .noSurface: "No surface was detected here. Scan this area before taking the photo."
        case .noDepth: "No depth here. Try a point closer than 5 m on a non-reflective surface."
        case .tooFewPoints: "Add more points."
        case .pointsNotOnOnePlane: "Area points must lie on one flat surface."
        case .noSurfaceNormal: "Tap a flat surface, like a wall, floor or table."
        case .pointsInLine: "Spread the 3 points around the circle's edge."
        }
    }
}

public enum MeasurementKind: String, Sendable, Codable, CaseIterable {
    /// Straight distance between 2 points (metres).
    case distance
    /// Sum of segment lengths through 2+ points (metres).
    case polyline
    /// Vertical difference between 2 points along world y (metres).
    case height
    /// Area of a polygon of 3+ points on one plane (square metres).
    case area
    /// Angle at the middle of 3 points (radians).
    case angle
    /// Angle between the two surfaces under 2 tapped points, across their edge (radians).
    case surfaceAngle
    /// Diameter of the circle through 3 points on its rim (metres).
    case circle

    public var minPoints: Int {
        switch self {
        case .distance, .height, .polyline, .surfaceAngle: 2
        case .area, .angle, .circle: 3
        }
    }

    /// Points after which the measurement is complete; nil when the user ends it (polyline, area).
    public var fixedPointCount: Int? {
        switch self {
        case .distance, .height, .surfaceAngle: 2
        case .angle, .circle: 3
        case .polyline, .area: nil
        }
    }

    /// Value is a length in metres.
    public var isLength: Bool {
        switch self {
        case .distance, .polyline, .height, .circle: true
        case .area, .angle, .surfaceAngle: false
        }
    }

    /// Value is an angle in radians.
    public var isAngle: Bool { self == .angle || self == .surfaceAngle }
}

/// A computed value with its source and ± (2 sigma).
public struct MeasurementResult: Equatable, Sendable {
    public var kind: MeasurementKind
    /// SI value: metres, square metres or radians.
    public var value: Double
    /// Shown ± (2 sigma), same unit as `value`.
    public var error: Double
    public var source: MeasurementSource
    /// True when any point is farther than the error model's far distance.
    public var farWarning: Bool

    public init(kind: MeasurementKind, value: Double, error: Double, source: MeasurementSource, farWarning: Bool = false) {
        self.kind = kind
        self.value = value
        self.error = error
        self.source = source
        self.farWarning = farWarning
    }

    /// User-typed tape value (MEA-6). `error` is the user's stated tolerance, if any.
    public static func manual(kind: MeasurementKind, value: Double, error: Double = 0) -> MeasurementResult {
        MeasurementResult(kind: kind, value: value, error: error, source: .manual)
    }
}

public enum MeasurementCalculator {
    /// Maximum distance of an area point from the polygon's best-fit plane.
    public static let areaPlanarityTolerance = 0.03

    public static func compute(_ kind: MeasurementKind, points: [ResolvedPoint],
                               farDistance: Double = 3) -> Result<MeasurementResult, RefusalReason> {
        guard points.count >= kind.minPoints, kind.fixedPointCount.map({ points.count == $0 }) ?? true else {
            return .failure(.tooFewPoints)
        }
        if kind == .surfaceAngle { return surfaceAngle(points[0], points[1], farDistance: farDistance) }
        let world = points.map(\.world)
        if kind == .circle, Circle3D(through: world[0], world[1], world[2]) == nil {
            return .failure(.pointsInLine)
        }
        if kind == .area {
            guard let fit = PlaneFitter.leastSquares(world),
                  world.allSatisfy({ abs(fit.plane.signedDistance(to: $0)) <= areaPlanarityTolerance }) else {
                return .failure(.pointsNotOnOnePlane)
            }
        }
        let f = function(for: kind)
        let sigma = ErrorPropagation.sigma(of: f, points: world, sigmas: points.map(\.sigma))
        let source: MeasurementSource = points.allSatisfy { $0.source == .lidar } ? .lidar : .surface
        return .success(MeasurementResult(
            kind: kind, value: f(world), error: 2 * sigma, source: source,
            farWarning: points.contains { $0.cameraDistance > farDistance }
        ))
    }

    public static func function(for kind: MeasurementKind) -> ([Vec3]) -> Double {
        switch kind {
        case .distance: { ($0[1] - $0[0]).norm }
        case .polyline: { p in zip(p, p.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).norm } }
        case .height: { abs($0[1].y - $0[0].y) }
        case .area: polygonArea
        // Depends on surface normals, not point positions; see `surfaceAngle`.
        case .surfaceAngle: { _ in .nan }
        case .circle: { p in 2 * (Circle3D(through: p[0], p[1], p[2])?.radius ?? 0) }
        case .angle: { p in
            guard let u = (p[0] - p[1]).normalized(), let v = (p[2] - p[1]).normalized() else { return 0 }
            return acos(max(-1, min(1, u.dot(v))))
        }
        }
    }

    /// One-sigma error of a surface normal's direction (radians), per source.
    public static func normalSigma(_ source: MeasurementSource) -> Double {
        source == .lidar ? 0.25 * .pi / 180 : 0.5 * .pi / 180
    }

    /// Dihedral angle between the surfaces at two points; normals must face the camera.
    static func surfaceAngle(_ a: ResolvedPoint, _ b: ResolvedPoint, farDistance: Double) -> Result<MeasurementResult, RefusalReason> {
        guard let na = a.normal?.normalized(), let nb = b.normal?.normalized() else { return .failure(.noSurfaceNormal) }
        let value = Double.pi - acos(max(-1, min(1, na.dot(nb))))
        let sa = normalSigma(a.source), sb = normalSigma(b.source)
        let source: MeasurementSource = a.source == .lidar && b.source == .lidar ? .lidar : .surface
        return .success(MeasurementResult(
            kind: .surfaceAngle, value: value, error: 2 * (sa * sa + sb * sb).squareRoot(), source: source,
            farWarning: a.cameraDistance > farDistance || b.cameraDistance > farDistance
        ))
    }

    /// Area of a planar 3D polygon (vector area magnitude).
    public static func polygonArea(_ p: [Vec3]) -> Double {
        guard p.count >= 3 else { return 0 }
        var s = Vec3.zero
        for i in p.indices {
            s += p[i].cross(p[(i + 1) % p.count])
        }
        return s.norm / 2
    }
}
