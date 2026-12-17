import Foundation

/// Display units for lengths (PRD MEA-7). Values are always stored in metres.
public enum LengthUnit: String, Sendable, Codable, CaseIterable {
    case millimetres = "mm"
    case centimetres = "cm"
    case metres = "m"
    case inches = "in"
    /// Feet and inches with 1/16 inch fractions.
    case feetInches = "ft-in"

    public var isImperial: Bool { self == .inches || self == .feetInches }

    /// Default unit for a locale: feet-inches for US customary, centimetres otherwise.
    public static func `default`(for locale: Locale) -> LengthUnit {
        locale.measurementSystem == .us ? .feetInches : .centimetres
    }
}

/// Formats SI values for display. Uses "." as the decimal separator; localising
/// separators is left to the UI layer.
public enum UnitFormatter {
    public static let metresPerInch = 0.0254
    /// Smallest imperial step: 1/16 inch.
    public static let fractionDenominator = 16

    public static func length(_ metres: Double, unit: LengthUnit) -> String {
        switch unit {
        case .millimetres: return "\(fixed(metres * 1000, 0)) mm"
        case .centimetres: return "\(fixed(metres * 100, 1)) cm"
        case .metres: return "\(fixed(metres, 3)) m"
        case .inches: return "\(inchesText(metres)) in"
        case .feetInches: return feetInchesText(metres)
        }
    }

    /// The ± part. Feet-inches errors are shown in inches.
    public static func error(_ metres: Double, unit: LengthUnit) -> String {
        "± " + length(abs(metres), unit: unit == .feetInches ? .inches : unit)
    }

    /// "1.234 m ± 0.008 m".
    public static func lengthWithError(_ metres: Double, error: Double, unit: LengthUnit) -> String {
        "\(length(metres, unit: unit)) \(self.error(error, unit: unit))"
    }

    /// Square metres for metric units, square feet for imperial.
    public static func area(_ squareMetres: Double, unit: LengthUnit) -> String {
        if unit.isImperial {
            let ft2 = squareMetres / (metresPerInch * 12 * metresPerInch * 12)
            return "\(fixed(ft2, 2)) ft²"
        }
        return "\(fixed(squareMetres, 2)) m²"
    }

    public static func angle(_ radians: Double) -> String {
        "\(fixed(radians * 180 / .pi, 1))°"
    }

    /// Formats a result of any kind with its ±.
    public static func result(_ r: MeasurementResult, unit: LengthUnit) -> String {
        switch r.kind {
        case .distance, .polyline, .height:
            return lengthWithError(r.value, error: r.error, unit: unit)
        case .circle:
            return "⌀ " + lengthWithError(r.value, error: r.error, unit: unit)
        case .area:
            return "\(area(r.value, unit: unit)) ± \(area(r.error, unit: unit))"
        case .angle, .surfaceAngle:
            return "\(angle(r.value)) ± \(angle(r.error))"
        }
    }

    // MARK: - Helpers

    static func fixed(_ v: Double, _ decimals: Int) -> String {
        var s = String(format: "%.\(decimals)f", v)
        // Avoid "-0.0".
        if s.hasPrefix("-"), Double(s) == 0 { s.removeFirst() }
        return s
    }

    /// Whole and fractional sixteenths, rounded to the nearest 1/16 inch.
    static func sixteenths(_ metres: Double) -> (negative: Bool, total: Int) {
        let n = Int((abs(metres) / metresPerInch * Double(fractionDenominator)).rounded())
        return (metres < 0 && n > 0, n)
    }

    static func fractionText(_ sixteenths: Int) -> String? {
        guard sixteenths > 0 else { return nil }
        var num = sixteenths, den = fractionDenominator
        while num % 2 == 0 { num /= 2; den /= 2 }
        return "\(num)/\(den)"
    }

    static func inchesText(_ metres: Double) -> String {
        let (neg, total) = sixteenths(metres)
        let whole = total / fractionDenominator
        let frac = fractionText(total % fractionDenominator)
        let body: String
        switch (whole, frac) {
        case (0, let f?): body = f
        case (let w, let f?): body = "\(w) \(f)"
        case (let w, nil): body = "\(w)"
        }
        return (neg ? "-" : "") + body
    }

    static func feetInchesText(_ metres: Double) -> String {
        let (neg, total) = sixteenths(metres)
        let perFoot = 12 * fractionDenominator
        let feet = total / perFoot
        let rest = total % perFoot
        let inches = rest / fractionDenominator
        let frac = fractionText(rest % fractionDenominator)
        let inchText = frac.map { "\(inches) \($0)" } ?? "\(inches)"
        return (neg ? "-" : "") + "\(feet)' \(inchText)\""
    }
}

/// Parses typed lengths for manual override (MEA-6). Returns metres, or nil if the text
/// is not a length. Accepts "," or "." decimals, inch fractions like "3 1/2", and
/// feet-inches like `5' 3 1/2"`. A bare number in feet-inches mode is feet.
public enum UnitParser {
    public static func length(_ text: String, unit: LengthUnit) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !t.isEmpty else { return nil }
        let inch = UnitFormatter.metresPerInch
        switch unit {
        case .millimetres: return number(strip(t, "mm")).map { $0 / 1000 }
        case .centimetres: return number(strip(t, "cm")).map { $0 / 100 }
        case .metres: return number(strip(t, "m")).map { $0 }
        case .inches: return inches(strip(strip(t, "in"), "\"")).map { $0 * inch }
        case .feetInches:
            let parts = t.split(separator: "'", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 1 { return number(strip(t, "ft")).map { $0 * 12 * inch } }
            guard let feet = number(String(parts[0])) else { return nil }
            let rest = strip(strip(String(parts[1]), "in"), "\"")
            let ins = rest.isEmpty ? 0 : inches(rest)
            return ins.map { (feet * 12 + $0) * inch }
        }
    }

    private static func strip(_ s: String, _ suffix: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.hasSuffix(suffix) ? String(t.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces) : t
    }

    private static func number(_ s: String) -> Double? {
        guard let v = Double(s.trimmingCharacters(in: .whitespaces)), v.isFinite, v >= 0 else { return nil }
        return v
    }

    /// "3", "3.5", "1/2" or "3 1/2".
    private static func inches(_ s: String) -> Double? {
        let parts = s.split(separator: " ").map(String.init)
        func fraction(_ f: String) -> Double? {
            let nd = f.split(separator: "/")
            guard nd.count == 2, let n = number(String(nd[0])), let d = number(String(nd[1])), d > 0 else { return nil }
            return n / d
        }
        switch parts.count {
        case 1: return parts[0].contains("/") ? fraction(parts[0]) : number(parts[0])
        case 2:
            guard let w = number(parts[0]), let f = fraction(parts[1]) else { return nil }
            return w + f
        default: return nil
        }
    }
}
