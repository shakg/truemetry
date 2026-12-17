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
        case .circle: "Circle"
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
        case .circle: "circle.dashed"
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
        case .circle: return "⌀ " + UnitFormatter.length(r.value, unit: unit)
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

/// Draws measurement shapes into a SwiftUI Canvas. Shared by the live camera view and the
/// editor so a measurement looks the same in both.
enum MeasureDrawing {
    /// Draws `kind` through `points` and returns where its label goes (nil when off screen).
    @discardableResult
    static func shape(_ ctx: inout GraphicsContext, kind: MeasurementKind, points: [Vec3],
                      project: (Vec3) -> CGPoint?, color: Color, width: CGFloat, dashed: Bool) -> CGPoint? {
        guard let shape = MeasurementShape.make(kind, points: points) else { return nil }
        if shape.guide.count == 2, let a = project(shape.guide[0]), let b = project(shape.guide[1]) {
            var guide = Path()
            guide.addLines([a, b])
            ctx.stroke(guide, with: .color(color.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        }
        let pts = shape.path.compactMap(project)
        guard !pts.isEmpty else { return nil }
        var path = Path()
        path.addLines(pts)
        if shape.closed, pts.count >= 3 {
            path.closeSubpath()
            if shape.filled { ctx.fill(path, with: .color(color.opacity(0.2))) }
        }
        let dash: [CGFloat] = dashed ? [8, 6] : []
        ctx.stroke(path, with: .color(.black.opacity(0.35)),
                   style: StrokeStyle(lineWidth: width + 2, lineCap: .round, lineJoin: .round, dash: dash))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
        guard let anchor = project(shape.labelAnchor) else { return nil }
        // Lines get their label just above them; areas, circles and angles at their centre.
        switch kind {
        case .area, .circle: return anchor
        case .angle: return CGPoint(x: anchor.x, y: anchor.y - 28)
        default: return CGPoint(x: anchor.x, y: anchor.y - 18)
        }
    }

    /// Rounded value label with a coloured outline, kept inside `bounds`.
    static func label(_ ctx: inout GraphicsContext, text: String, at point: CGPoint, color: Color, bounds: CGRect,
                      font: Font = .caption.weight(.semibold)) {
        let t = ctx.resolve(Text(text).font(font).foregroundStyle(.white))
        let s = t.measure(in: CGSize(width: 320, height: 60))
        let hw = s.width / 2 + 10, hh = s.height / 2 + 6
        let p = CGPoint(x: min(max(point.x, bounds.minX + hw), max(bounds.minX + hw, bounds.maxX - hw)),
                        y: min(max(point.y, bounds.minY + hh), max(bounds.minY + hh, bounds.maxY - hh)))
        let rect = CGRect(x: p.x - s.width / 2 - 8, y: p.y - s.height / 2 - 4, width: s.width + 16, height: s.height + 8)
        ctx.fill(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(.black.opacity(0.7)))
        ctx.stroke(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(color), lineWidth: 1.5)
        ctx.draw(t, at: p)
    }

    static func dot(_ ctx: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, fill: Color, stroke: Color? = nil) {
        let path = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(path, with: .color(fill))
        if let stroke { ctx.stroke(path, with: .color(stroke), lineWidth: 2.5) }
    }
}
