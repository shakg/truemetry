import ExportKit
import MeasureCore
import SwiftUI
import Storage

/// Source badge shown next to every value (MEA-4).
struct SourceBadge: View {
    let source: MeasurementSource

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
            .accessibilityLabel("Source: \(title)")
    }

    private var title: String { source.title }

    private var color: Color {
        switch source {
        case .surface: .blue
        case .lidar: .green
        case .manual: .orange
        }
    }
}

struct TierBadge: View {
    let tier: DeviceTier

    var body: some View {
        switch tier {
        case .precision: SourceBadge(source: .lidar)
        case .surface, .unsupported: SourceBadge(source: .surface)
        }
    }
}

enum Palette {
    /// ANN-1: 8 colour presets.
    /// Same colours as exports (ExportKit.AnnotationStyle).
    static let colors: [Color] = AnnotationStyle.colors.map { Color(uiColor: $0) }
    /// ANN-1: 3 line thickness presets (points).
    static let lineWidths: [CGFloat] = AnnotationStyle.lineWidths

    static func color(_ i: Int) -> Color { colors[((i % colors.count) + colors.count) % colors.count] }
    static func lineWidth(_ i: Int) -> CGFloat { lineWidths[min(max(i, 0), lineWidths.count - 1)] }
}

extension MeasurementKind {
    var title: String {
        switch self {
        case .distance: "Distance"
        case .polyline: "Path"
        case .height: "Height"
        case .area: "Area"
        case .angle: "Angle"
        case .surfaceAngle: "Surfaces"
        }
    }

    var symbol: String {
        switch self {
        case .distance: "ruler"
        case .polyline: "point.topleft.down.to.point.bottomright.curvepath"
        case .height: "arrow.up.and.down"
        case .area: "square.dashed"
        case .angle: "angle"
        case .surfaceAngle: "square.split.diagonal"
        }
    }
}

/// Unit preference (MEA-7), defaulting to the device locale.
struct UnitPreference {
    static let key = "lengthUnit"
    static var defaultRaw: String { LengthUnit.default(for: .current).rawValue }
}

extension LengthUnit {
    var title: String {
        switch self {
        case .millimetres: "Millimetres"
        case .centimetres: "Centimetres"
        case .metres: "Metres"
        case .inches: "Inches"
        case .feetInches: "Feet and inches"
        }
    }
}

enum ValueText {
    /// Value with ± for measured results; manual values have no ±.
    static func text(_ r: MeasurementResult, unit: LengthUnit) -> String {
        guard r.source == .manual else { return UnitFormatter.result(r, unit: unit) }
        switch r.kind {
        case .distance, .polyline, .height: return UnitFormatter.length(r.value, unit: unit)
        case .area: return UnitFormatter.area(r.value, unit: unit)
        case .angle, .surfaceAngle: return UnitFormatter.angle(r.value)
        }
    }
}

/// One row of a measurement list: colour, label, value with ±, source badge.
struct MeasurementRow: View {
    let measurement: SavedMeasurement
    let unit: LengthUnit

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Palette.color(measurement.colorIndex)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(measurement.label.isEmpty ? measurement.kind.title : measurement.label)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(ValueText.text(measurement.shown, unit: unit))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if measurement.farWarning && measurement.manualValue == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Far away: wider error")
            }
            SourceBadge(source: measurement.shown.source)
        }
        .contentShape(Rectangle())
    }
}

extension MeasurementSource {
    var title: String {
        switch self {
        case .surface: "Surface"
        case .lidar: "LiDAR"
        case .manual: "Manual"
        }
    }
}
