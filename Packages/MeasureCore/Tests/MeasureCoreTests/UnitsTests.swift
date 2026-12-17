import Foundation
import Testing
@testable import MeasureCore

@Suite struct UnitsTests {
    @Test func metricFormats() {
        #expect(UnitFormatter.length(1.23456, unit: .millimetres) == "1235 mm")
        #expect(UnitFormatter.length(1.23456, unit: .centimetres) == "123.5 cm")
        #expect(UnitFormatter.length(1.23456, unit: .metres) == "1.235 m")
        #expect(UnitFormatter.length(-0.00001, unit: .centimetres) == "0.0 cm")
    }

    @Test func imperialFractions() {
        #expect(UnitFormatter.length(1.0, unit: .feetInches) == "3' 3 3/8\"")
        #expect(UnitFormatter.length(1.0, unit: .inches) == "39 3/8 in")
        #expect(UnitFormatter.length(0.0254 * 0.5, unit: .inches) == "1/2 in")
        #expect(UnitFormatter.length(0.0254 * (12 * 5 + 3 + 7.0 / 16), unit: .feetInches) == "5' 3 7/16\"")
        // 11.998 in rounds up to a whole foot.
        #expect(UnitFormatter.length(0.0254 * 11.998, unit: .feetInches) == "1' 0\"")
        #expect(UnitFormatter.length(0, unit: .feetInches) == "0' 0\"")
        #expect(UnitFormatter.length(-0.0254 * 2.25, unit: .inches) == "-2 1/4 in")
    }

    @Test func errorsAndResults() {
        #expect(UnitFormatter.lengthWithError(1.2, error: 0.008, unit: .centimetres) == "120.0 cm ± 0.8 cm")
        #expect(UnitFormatter.error(0.0254 * 0.375, unit: .feetInches) == "± 3/8 in")
        let area = MeasurementResult(kind: .area, value: 3, error: 0.02, source: .lidar)
        #expect(UnitFormatter.result(area, unit: .metres) == "3.00 m² ± 0.02 m²")
        #expect(UnitFormatter.area(1, unit: .feetInches) == "10.76 ft²")
        let angle = MeasurementResult(kind: .angle, value: .pi / 2, error: 0.01, source: .surface)
        #expect(UnitFormatter.result(angle, unit: .metres) == "90.0° ± 0.6°")
    }

    @Test func defaultUnitFromLocale() {
        #expect(LengthUnit.default(for: Locale(identifier: "en_US")) == .feetInches)
        #expect(LengthUnit.default(for: Locale(identifier: "de_DE")) == .centimetres)
        #expect(LengthUnit.default(for: Locale(identifier: "tr_TR")) == .centimetres)
    }
}
