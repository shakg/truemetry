import Foundation

/// Per-point error model (PRD "Error model"):
/// sigma = a + b × camera distance + fit RMS (+ tracking term in Surface mode).
/// The ± shown to the user is 2 sigma, combined over the measurement's points.
///
/// The default coefficients are starting guesses; M0 fits `a` and `b` per tier from the
/// tape-measure test data in docs/accuracy/.
public struct ErrorModel: Equatable, Sendable, Codable {
    /// Constant term (metres).
    public var a: Double
    /// Growth per metre of camera distance (metres per metre).
    public var b: Double
    /// Extra term for tracking drift (metres); used for Surface mode.
    public var tracking: Double
    /// Extra term when depth falls back to bilinear sampling (metres).
    public var bilinearPenalty: Double
    /// Distance beyond which values get a warning and sigma is scaled by `farScale`.
    public var farDistance: Double
    public var farScale: Double

    public init(a: Double, b: Double, tracking: Double = 0, bilinearPenalty: Double = 0,
                farDistance: Double = 3, farScale: Double = 1.5) {
        self.a = a
        self.b = b
        self.tracking = tracking
        self.bilinearPenalty = bilinearPenalty
        self.farDistance = farDistance
        self.farScale = farScale
    }

    /// Surface mode: aims at a 2 cm median at 0.5–3 m.
    public static let surface = ErrorModel(a: 0.004, b: 0.004, tracking: 0.003)
    /// Precision (LiDAR) mode: aims at a 1 cm median at 0.5–3 m.
    public static let lidar = ErrorModel(a: 0.002, b: 0.002, bilinearPenalty: 0.005)

    public static func forSource(_ s: MeasurementSource) -> ErrorModel {
        s == .lidar ? .lidar : .surface
    }

    /// One-sigma error of a point (metres).
    public func sigma(cameraDistance d: Double, fitRMS: Double = 0, bilinear: Bool = false) -> Double {
        var s = a + b * max(0, d) + max(0, fitRMS) + tracking
        if bilinear { s += bilinearPenalty }
        if d > farDistance { s *= farScale }
        return s
    }
}

/// Propagation of independent, isotropic point errors through a measurement function.
public enum ErrorPropagation {
    /// First-order sigma of `f(points)` when each point has isotropic sigma `sigmas[i]`:
    /// sqrt(Σ σᵢ² |∇ᵢ f|²), with gradients by central differences.
    public static func sigma(of f: ([Vec3]) -> Double, points: [Vec3], sigmas: [Double], step: Double = 1e-6) -> Double {
        precondition(points.count == sigmas.count, "One sigma per point")
        var variance = 0.0
        var p = points
        for i in points.indices {
            var g2 = 0.0
            for axis in 0..<3 {
                let orig = p[i][axis]
                p[i][axis] = orig + step
                let fp = f(p)
                p[i][axis] = orig - step
                let fm = f(p)
                p[i][axis] = orig
                let g = (fp - fm) / (2 * step)
                g2 += g * g
            }
            variance += sigmas[i] * sigmas[i] * g2
        }
        return variance.squareRoot()
    }
}
