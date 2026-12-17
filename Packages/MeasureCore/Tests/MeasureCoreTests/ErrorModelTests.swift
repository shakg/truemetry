import Foundation
import Testing
@testable import MeasureCore

@Suite struct ErrorModelTests {
    @Test func sigmaFormula() {
        let m = ErrorModel(a: 0.002, b: 0.003, tracking: 0.001, bilinearPenalty: 0.004, farDistance: 3, farScale: 2)
        #expect(approx(m.sigma(cameraDistance: 2), 0.002 + 0.006 + 0.001))
        #expect(approx(m.sigma(cameraDistance: 2, fitRMS: 0.005), 0.014))
        #expect(approx(m.sigma(cameraDistance: 2, bilinear: true), 0.013))
        #expect(approx(m.sigma(cameraDistance: 4), 2 * (0.002 + 0.012 + 0.001)))
        #expect(ErrorModel.forSource(.lidar) == .lidar)
        #expect(ErrorModel.lidar.sigma(cameraDistance: 2) < ErrorModel.surface.sigma(cameraDistance: 2))
    }

    @Test func propagationForDistanceMatchesClosedForm() {
        let f = MeasurementCalculator.function(for: .distance)
        let s = ErrorPropagation.sigma(of: f, points: [Vec3(0, 0, 0), Vec3(1, 2, -1)], sigmas: [0.003, 0.004])
        #expect(approx(s, 0.005, 1e-8))
    }

    @Test func propagationForAngle() {
        // Right angle with 1 m arms: dθ/dA = 1/|BA|, dθ/dC = 1/|BC|, |dθ/dB| = √2.
        let f = MeasurementCalculator.function(for: .angle)
        let s = ErrorPropagation.sigma(of: f, points: [Vec3(1, 0, 0), .zero, Vec3(0, 1, 0)], sigmas: [0.01, 0.01, 0.01])
        #expect(approx(s, 0.01 * 2.0.squareRoot() * 2.0.squareRoot(), 1e-6))
    }
}
