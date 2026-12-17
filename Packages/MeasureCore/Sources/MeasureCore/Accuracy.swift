import Foundation

/// One tape-measure check: what the app measured against the steel-tape truth
/// (PRD "Test protocol"). Lengths in metres.
public struct AccuracySample: Equatable, Sendable {
    public var measured: Double
    /// Shown ± (2 sigma).
    public var error: Double
    public var tape: Double
    public var source: MeasurementSource
    /// Mean camera distance of the points, for the 1/2/3 m buckets.
    public var cameraDistance: Double

    public init(measured: Double, error: Double, tape: Double, source: MeasurementSource, cameraDistance: Double) {
        self.measured = measured
        self.error = error
        self.tape = tape
        self.source = source
        self.cameraDistance = cameraDistance
    }

    public var absoluteError: Double { abs(measured - tape) }
    /// True when the shown ± contains the tape value.
    public var withinShownError: Bool { absoluteError <= error }
}

/// Summary statistics used for the M0 gate and release checks.
public struct AccuracySummary: Equatable, Sendable {
    public var count: Int
    public var median: Double
    public var p95: Double
    /// Fraction of samples whose ± contains the tape value (target ≥ 0.9).
    public var coverage: Double

    public static func of(_ samples: [AccuracySample]) -> AccuracySummary? {
        guard !samples.isEmpty else { return nil }
        let e = samples.map(\.absoluteError).sorted()
        return AccuracySummary(
            count: e.count, median: percentile(e, 0.5), p95: percentile(e, 0.95),
            coverage: Double(samples.filter(\.withinShownError).count) / Double(samples.count)
        )
    }

    /// Linear-interpolated percentile of sorted values.
    public static func percentile(_ sorted: [Double], _ q: Double) -> Double {
        guard sorted.count > 1 else { return sorted.first ?? 0 }
        let pos = q * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down)), hi = min(lo + 1, sorted.count - 1)
        return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
    }

    /// PRD release rule: fails when the median got more than 20% worse.
    public func regressed(from baseline: AccuracySummary) -> Bool {
        median > baseline.median * 1.2
    }
}
