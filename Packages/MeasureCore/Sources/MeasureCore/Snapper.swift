import Foundation

/// What a tap snapped to (PRD MEA-3).
public enum SnapKind: String, Sendable, Codable {
    case none
    /// An existing point of the current or another measurement.
    case point
    /// Intersection line of two saved surfaces.
    case edge
    /// Point where three saved surfaces meet.
    case corner
}

public struct SnappedPoint: Equatable, Sendable {
    public var point: ResolvedPoint
    public var kind: SnapKind

    public init(point: ResolvedPoint, kind: SnapKind) {
        self.point = point
        self.kind = kind
    }
}

/// Resolves taps with snapping: existing points first, then corners, then edges,
/// then a plain surface or depth hit. Works in sensor pixels.
public struct Snapper: Sendable {
    public var resolver: PointResolver
    /// Snap radius in sensor pixels.
    public var radius: Double
    /// Edge and corner points are less certain than flat-surface points: the PRD
    /// targets a 3 cm median there versus 2 cm on flat surfaces.
    public static let edgeSigmaScale = 1.5
    public static let cornerSigmaScale = 1.5
    /// How far outside both surfaces' boundaries an edge or corner may lie (metres).
    public static let boundaryMargin = 0.15

    struct Edge: Sendable {
        var line: Line3
        var a: SurfacePlane
        var b: SurfacePlane
    }

    let edges: [Edge]
    /// World points where three saved surfaces meet inside their boundaries.
    public let corners: [Vec3]

    public init(resolver: PointResolver, radius: Double) {
        self.resolver = resolver
        self.radius = radius
        let planes = resolver.planes
        let m = Self.boundaryMargin
        var edges: [Edge] = []
        for i in planes.indices {
            for j in planes.indices where j > i {
                if let line = EdgeCornerSolver.edge(planes[i].plane, planes[j].plane) {
                    edges.append(Edge(line: line, a: planes[i], b: planes[j]))
                }
            }
        }
        var corners: [Vec3] = []
        for i in planes.indices {
            for j in planes.indices where j > i {
                for k in planes.indices where k > j {
                    let (a, b, c) = (planes[i], planes[j], planes[k])
                    if let p = EdgeCornerSolver.corner(a.plane, b.plane, c.plane),
                       a.contains(p, margin: m), b.contains(p, margin: m), c.contains(p, margin: m) {
                        corners.append(p)
                    }
                }
            }
        }
        self.edges = edges
        self.corners = corners
    }

    /// Resolves a tap at a sensor pixel. `existing` are points already placed; the
    /// nearest one within the radius wins over everything else.
    public func resolve(pixel: Vec2, existing: [ResolvedPoint] = []) -> Result<SnappedPoint, RefusalReason> {
        let camera = resolver.camera
        guard camera.intrinsics.contains(pixel: pixel) else { return .failure(.outsideImage) }

        if let p = nearest(existing, to: pixel, by: { camera.project($0.world) }) {
            return .success(SnappedPoint(point: p, kind: .point))
        }
        if let c = nearest(corners, to: pixel, by: { camera.project($0) }) {
            let d = (c - camera.position).norm
            let sigma = resolver.surfaceModel.sigma(cameraDistance: d) * Self.cornerSigmaScale
            return .success(SnappedPoint(
                point: ResolvedPoint(world: c, source: .surface, sigma: sigma, cameraDistance: d), kind: .corner))
        }
        let ray = camera.ray(throughPixel: pixel)
        let m = Self.boundaryMargin
        let onEdges: [(Vec3, Edge)] = edges.compactMap { e in
            guard let p = EdgeCornerSolver.snap(ray, to: e.line), ray.parameter(closestTo: p) > 0,
                  e.a.contains(p, margin: m), e.b.contains(p, margin: m) else { return nil }
            return (p, e)
        }
        if let (p, _) = nearest(onEdges, to: pixel, by: { camera.project($0.0) }) {
            let d = (p - camera.position).norm
            let sigma = resolver.surfaceModel.sigma(cameraDistance: d) * Self.edgeSigmaScale
            return .success(SnappedPoint(
                point: ResolvedPoint(world: p, source: .surface, sigma: sigma, cameraDistance: d), kind: .edge))
        }
        return resolver.resolve(pixel: pixel).map { SnappedPoint(point: $0, kind: .none) }
    }

    private func nearest<T>(_ items: [T], to pixel: Vec2, by project: (T) -> Vec2?) -> T? {
        var best: (T, Double)?
        for item in items {
            guard let q = project(item) else { continue }
            let d = (q - pixel).norm
            if d <= radius, d < (best?.1 ?? .infinity) { best = (item, d) }
        }
        return best?.0
    }
}
