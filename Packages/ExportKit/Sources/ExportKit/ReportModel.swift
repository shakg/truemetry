import Foundation
import MeasureCore

/// Plain export input, independent of SwiftData so it can cross actors and be tested.
public struct ReportItem: Sendable, Equatable {
    public var label: String
    public var kind: MeasurementKind
    /// What the user sees: manual value when overridden, otherwise measured.
    public var shown: MeasurementResult
    /// The camera measurement, before any manual override.
    public var measured: MeasurementResult
    public var points: [Vec3]
    public var colorIndex: Int
    public var lineWidthIndex: Int

    public init(label: String, kind: MeasurementKind, shown: MeasurementResult, measured: MeasurementResult,
                points: [Vec3], colorIndex: Int = 0, lineWidthIndex: Int = 1) {
        self.label = label
        self.kind = kind
        self.shown = shown
        self.measured = measured
        self.points = points
        self.colorIndex = colorIndex
        self.lineWidthIndex = lineWidthIndex
    }

    public var title: String { label.isEmpty ? kind.exportTitle : label }
    public var isManual: Bool { shown.source == .manual }
}

public struct ReportNote: Sendable, Equatable {
    public var text: String
    public var point: Vec3?

    public init(text: String, point: Vec3?) {
        self.text = text
        self.point = point
    }
}

public struct ReportCapture: Sendable {
    public var title: String
    public var meta: CaptureMeta
    /// Photo bytes in sensor orientation (HEIC or JPEG); nil when not downloaded yet.
    public var photo: Data?
    public var items: [ReportItem]
    public var notes: [ReportNote]

    public init(title: String, meta: CaptureMeta, photo: Data?, items: [ReportItem], notes: [ReportNote] = []) {
        self.title = title
        self.meta = meta
        self.photo = photo
        self.items = items
        self.notes = notes
    }

    /// Mean distance from the camera to a measurement's points (metres).
    public func cameraDistance(of item: ReportItem) -> Double {
        let c = meta.cameraTransform.translation
        guard !item.points.isEmpty else { return 0 }
        return item.points.map { ($0 - c).norm }.reduce(0, +) / Double(item.points.count)
    }
}

public struct ReportProject: Sendable {
    public var name: String
    public var captures: [ReportCapture]

    public init(name: String, captures: [ReportCapture]) {
        self.name = name
        self.captures = captures
    }
}

public enum PaperSize: String, Sendable, CaseIterable {
    case a4, letter

    /// Size in PDF points.
    public var size: (width: Double, height: Double) {
        switch self {
        case .a4: (595.28, 841.89)
        case .letter: (612, 792)
        }
    }

    /// US and Canada use Letter; everyone else A4.
    public static func `default`(for locale: Locale) -> PaperSize {
        ["US", "CA"].contains(locale.region?.identifier ?? "") ? .letter : .a4
    }
}

public struct ReportOptions: Sendable {
    public var unit: LengthUnit
    public var paper: PaperSize
    public var companyName: String
    /// PNG or JPEG logo for the cover.
    public var logo: Data?
    public var date: Date

    public init(unit: LengthUnit, paper: PaperSize, companyName: String = "", logo: Data? = nil, date: Date = Date()) {
        self.unit = unit
        self.paper = paper
        self.companyName = companyName
        self.logo = logo
        self.date = date
    }
}

extension MeasurementKind {
    public var exportTitle: String {
        switch self {
        case .distance: "Distance"
        case .polyline: "Path"
        case .height: "Height"
        case .area: "Area"
        case .angle: "Angle"
        case .surfaceAngle: "Surface angle"
        case .circle: "Circle (diameter)"
        }
    }
}

extension MeasurementSource {
    public var exportTitle: String {
        switch self {
        case .surface: "Surface"
        case .lidar: "LiDAR"
        case .manual: "Manual"
        }
    }
}

/// Value text for tables: manual values have no ±.
public enum ExportText {
    public static func value(_ r: MeasurementResult, unit: LengthUnit) -> String {
        guard r.source == .manual else { return UnitFormatter.result(r, unit: unit) }
        switch r.kind {
        case .distance, .polyline, .height: return UnitFormatter.length(r.value, unit: unit)
        case .circle: return "⌀ " + UnitFormatter.length(r.value, unit: unit)
        case .area: return UnitFormatter.area(r.value, unit: unit)
        case .angle, .surfaceAngle: return UnitFormatter.angle(r.value)
        }
    }
}
