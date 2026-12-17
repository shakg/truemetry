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

@Suite struct UnitParserTests {
    @Test func metric() {
        #expect(UnitParser.length("123", unit: .millimetres) == 0.123)
        #expect(UnitParser.length("80,5 cm", unit: .centimetres) == 0.805)
        #expect(UnitParser.length(" 1.25 ", unit: .metres) == 1.25)
        #expect(UnitParser.length("abc", unit: .metres) == nil)
        #expect(UnitParser.length("-1", unit: .metres) == nil)
        #expect(UnitParser.length("", unit: .centimetres) == nil)
    }

    @Test func imperial() {
        let inch = 0.0254
        #expect(UnitParser.length("3 1/2", unit: .inches) == 3.5 * inch)
        #expect(UnitParser.length("1/4\"", unit: .inches) == 0.25 * inch)
        #expect(UnitParser.length("5' 3 1/2\"", unit: .feetInches) == (60 + 3.5) * inch)
        #expect(UnitParser.length("5'", unit: .feetInches) == 60 * inch)
        #expect(UnitParser.length("2", unit: .feetInches) == 24 * inch)
        #expect(UnitParser.length("5' x", unit: .feetInches) == nil)
        #expect(UnitParser.length("1/0", unit: .inches) == nil)
    }

    @Test func roundTripsFormatter() {
        for unit in LengthUnit.allCases {
            let text = UnitFormatter.length(1.2345, unit: unit)
            let back = UnitParser.length(text, unit: unit)
            #expect(back != nil)
            #expect(abs((back ?? 0) - 1.2345) < 0.001)
        }
    }
}
