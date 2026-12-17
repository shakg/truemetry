import Foundation
import MeasureCore

/// EXP-3: project, capture, label, type, value, unit, source, error.
public enum CSVExport {
    public static let header = ["project", "capture", "label", "type", "value", "unit", "source", "error"]

    public static func make(_ project: ReportProject, unit: LengthUnit) -> String {
        var rows = [header]
        for c in project.captures {
            for item in c.items {
                let (value, error, unitText) = numbers(item.shown, unit: unit)
                rows.append([project.name, c.title, item.label, item.kind.rawValue, value, unitText,
                             item.shown.source.rawValue, error])
            }
        }
        return encode(rows)
    }

    /// Numeric value and error in the export unit. Feet-inches export as decimal inches,
    /// so spreadsheets can sum them.
    static func numbers(_ r: MeasurementResult, unit: LengthUnit) -> (String, String, String) {
        func f(_ v: Double, _ d: Int) -> String { String(format: "%.\(d)f", v) }
        switch r.kind {
        case .distance, .polyline, .height, .circle:
            let (scale, name, digits): (Double, String, Int) = switch unit {
            case .millimetres: (1000, "mm", 0)
            case .centimetres: (100, "cm", 1)
            case .metres: (1, "m", 3)
            case .inches, .feetInches: (1 / UnitFormatter.metresPerInch, "in", 2)
            }
            return (f(r.value * scale, digits), f(r.error * scale, digits), name)
        case .area:
            if unit.isImperial {
                let s = 1 / (UnitFormatter.metresPerInch * 12 * UnitFormatter.metresPerInch * 12)
                return (f(r.value * s, 2), f(r.error * s, 2), "ft2")
            }
            return (f(r.value, 3), f(r.error, 3), "m2")
        case .angle, .surfaceAngle:
            let s = 180 / Double.pi
            return (f(r.value * s, 1), f(r.error * s, 1), "deg")
        }
    }

    /// RFC 4180: CRLF line ends; fields with comma, quote or newline are quoted.
    public static func encode(_ rows: [[String]]) -> String {
        rows.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func escape(_ field: String) -> String {
        // Guard against spreadsheet formula injection from user labels.
        var s = field
        if let first = s.first, "=+-@".contains(first), Double(s) == nil { s = "'" + s }
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Tape-measure log for docs/accuracy (PRD "Test protocol"): every length measurement
/// that has a typed tape value, with the measured value and its ±.
public enum AccuracyCSV {
    public static let header = ["device", "tier", "capture", "label", "type", "source", "camera_distance_m",
                                "measured_m", "error_m", "tape_m", "abs_error_m", "within_error"]

    public static func samples(_ project: ReportProject) -> [(ReportCapture, ReportItem, AccuracySample)] {
        project.captures.flatMap { c in
            c.items.compactMap { item -> (ReportCapture, ReportItem, AccuracySample)? in
                guard item.kind.isLength, item.isManual, item.measured.source != .manual else { return nil }
                let s = AccuracySample(measured: item.measured.value, error: item.measured.error, tape: item.shown.value,
                                       source: item.measured.source, cameraDistance: c.cameraDistance(of: item))
                return (c, item, s)
            }
        }
    }

    public static func make(_ project: ReportProject) -> String {
        func f(_ v: Double) -> String { String(format: "%.4f", v) }
        var rows = [header]
        for (c, item, s) in samples(project) {
            rows.append([c.meta.deviceModel, c.meta.tier.rawValue, c.title, item.label, item.kind.rawValue,
                         s.source.rawValue, f(s.cameraDistance), f(s.measured), f(s.error), f(s.tape),
                         f(s.absoluteError), s.withinShownError ? "yes" : "no"])
        }
        return CSVExport.encode(rows)
    }

    /// One line per source, e.g. "LiDAR: 30 readings, median 0.8 cm, 95th 1.6 cm, ± held 93%".
    public static func summary(_ project: ReportProject) -> [String] {
        let all = samples(project).map(\.2)
        return [MeasurementSource.lidar, .surface].compactMap { src in
            guard let s = AccuracySummary.of(all.filter { $0.source == src }) else { return nil }
            return String(format: "%@: %d readings, median %.1f cm, 95th %.1f cm, ± held %.0f%%",
                          src.exportTitle, s.count, s.median * 100, s.p95 * 100, s.coverage * 100)
        }
    }
}
