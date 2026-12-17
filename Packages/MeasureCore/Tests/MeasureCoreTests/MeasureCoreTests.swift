import Testing
import simd
@testable import MeasureCore

@Test func distanceBetweenPoints() {
    let d = MeasureCore.distance(SIMD3(0, 0, 0), SIMD3(3, 4, 0))
    #expect(abs(d - 5) < 1e-12)
}

@Test func sourceRawValuesAreStable() {
    #expect(MeasurementSource.allCases.map(\.rawValue) == ["surface", "lidar", "manual"])
}
