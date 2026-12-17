import Foundation

/// Spirit level reading for the surface at one point: how far it is off level (floors,
/// tables, shelves) or off plumb (walls, doors), from the surface normal and gravity.
public struct LevelReading: Equatable, Sendable {
    public enum Orientation: String, Sendable {
        /// Within 45° of level; `deviation` is the angle off level.
        case horizontal
        /// Within 45° of plumb; `deviation` is the angle off plumb.
        case vertical
    }

    public var orientation: Orientation
    /// Angle off level or plumb (radians, 0...π/4).
    public var deviation: Double
    /// About 95% error of `deviation` (radians).
    public var error: Double
    public var source: MeasurementSource
    /// Horizontal unit vector pointing uphill along a horizontal surface; nil for vertical
    /// surfaces and when exactly level.
    public var uphill: Vec3?
    /// Vertical surfaces: true when the top leans away from the viewer. Nil for horizontal
    /// surfaces and when exactly plumb.
    public var topLeansAway: Bool?

    /// Rise per unit run (tan of `deviation`): 0.01 is 1 cm per metre.
    public var slope: Double { tan(deviation) }

    /// True when the deviation can't be told apart from zero at this source's accuracy.
    public var isLevel: Bool { deviation <= error }

    /// - Parameters:
    ///   - normal: surface normal in world coordinates, facing the viewer.
    ///   - up: world up (opposite gravity); ARKit world is +y.
    public init?(normal: Vec3, source: MeasurementSource, up: Vec3 = Vec3(0, 1, 0)) {
        guard let n = normal.normalized(), let u = up.normalized() else { return nil }
        let c = n.dot(u)
        let horizontalPart = n - u * c
        // Angle between the surface and level; atan2 keeps precision near 0 and 90°.
        let tilt = atan2(horizontalPart.norm, abs(c))
        self.source = source
        error = 2 * MeasurementCalculator.normalSigma(source)
        if tilt <= .pi / 4 {
            orientation = .horizontal
            deviation = tilt
            // An upward normal leans toward downhill, so uphill is the opposite way.
            let upNormal = c >= 0 ? horizontalPart : -horizontalPart
            uphill = deviation > 1e-9 ? (-upNormal).normalized() : nil
            topLeansAway = nil
        } else {
            orientation = .vertical
            deviation = .pi / 2 - tilt
            uphill = nil
            // A viewer-facing normal tipped upward means the face looks up: the top leans back.
            topLeansAway = deviation > 1e-9 ? c > 0 : nil
        }
    }

    public init?(_ point: ResolvedPoint, up: Vec3 = Vec3(0, 1, 0)) {
        guard let n = point.normal else { return nil }
        self.init(normal: n, source: point.source, up: up)
    }
}
