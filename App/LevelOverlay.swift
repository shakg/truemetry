import MeasureCore
import SwiftUI

/// Spirit level for the surface under the reticle: bubble, angle off level or plumb,
/// slope and ±. Draws over the AR view; `project` maps world points to view points.
struct LevelOverlay: View {
    let reticle: ResolvedPoint?
    var unit: LengthUnit
    var project: @MainActor (Vec3) -> CGPoint?

    /// Deviation at which the bubble reaches the rim.
    private static let fullScale = 5 * Double.pi / 180

    private var reading: LevelReading? { reticle.flatMap { LevelReading($0) } }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                if let r = reading, let dir = screenDirection(r, at: center) {
                    UphillArrow(direction: dir).position(center)
                }
                VStack {
                    Spacer()
                    panel(reading, center: center)
                        .padding(.bottom, 120)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .allowsHitTesting(false)
        .sensoryFeedback(.success, trigger: reading?.isLevel == true) { _, new in new }
    }

    @ViewBuilder private func panel(_ r: LevelReading?, center: CGPoint) -> some View {
        HStack(spacing: 16) {
            Bubble(offset: r.map { bubbleOffset($0, at: center) } ?? .zero, isLevel: r?.isLevel ?? false,
                   active: r != nil)
            VStack(alignment: .leading, spacing: 2) {
                if let r {
                    Text(UnitFormatter.angle(r.deviation))
                        .font(.title.weight(.semibold).monospacedDigit())
                    Text(status(r)).font(.subheadline.weight(.medium))
                    Text("\(slopeText(r)) · ± \(UnitFormatter.angle(r.error)) · \(r.source.title)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                } else {
                    Text("Point at a flat surface").font(.subheadline.weight(.medium))
                    Text("Floor, table, shelf or wall").font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }
            .frame(minWidth: 150, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func status(_ r: LevelReading) -> String {
        switch r.orientation {
        case .horizontal:
            return r.isLevel ? "Level" : "Off level · arrow points to the high side"
        case .vertical:
            if r.isLevel { return "Plumb" }
            return r.topLeansAway == true ? "Off plumb · top leans away" : "Off plumb · top leans toward you"
        }
    }

    /// Rise per run in the user's units: mm per metre, or inches per foot.
    private func slopeText(_ r: LevelReading) -> String {
        switch unit {
        case .inches, .feetInches: String(format: "%.2f in/ft", r.slope * 12)
        default: String(format: "%.0f mm/m", r.slope * 1000)
        }
    }

    /// Uphill direction on screen (unit vector), for horizontal surfaces off level.
    private func screenDirection(_ r: LevelReading, at center: CGPoint) -> CGVector? {
        guard r.orientation == .horizontal, !r.isLevel, let up = r.uphill, let p = reticle?.world,
              let a = project(p), let b = project(p + up * 0.1) else { return nil }
        let dx = b.x - a.x, dy = b.y - a.y, len = (dx * dx + dy * dy).squareRoot()
        guard len > 1 else { return nil }
        return CGVector(dx: dx / len, dy: dy / len)
    }

    /// Bubble offset in the unit disc: it floats to the high side (horizontal surfaces),
    /// or up when a wall's top leans away and down when it leans toward you.
    private func bubbleOffset(_ r: LevelReading, at center: CGPoint) -> CGVector {
        let m = min(1, r.deviation / Self.fullScale)
        switch r.orientation {
        case .horizontal:
            guard let d = screenDirection(r, at: center) else { return .zero }
            return CGVector(dx: d.dx * m, dy: d.dy * m)
        case .vertical:
            guard let away = r.topLeansAway else { return .zero }
            return CGVector(dx: 0, dy: away ? -m : m)
        }
    }
}

private struct Bubble: View {
    let offset: CGVector
    let isLevel: Bool
    let active: Bool
    private let size: CGFloat = 64
    private let bubble: CGFloat = 18

    var body: some View {
        let travel = (size - bubble) / 2
        ZStack {
            Circle().fill(.white.opacity(0.12))
            Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1.5)
            Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1).frame(width: bubble + 6, height: bubble + 6)
            Circle()
                .fill(isLevel ? Color.green : Color.yellow)
                .frame(width: bubble, height: bubble)
                .offset(x: offset.dx * travel, y: offset.dy * travel)
                .opacity(active ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: offset)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Arrow from the reticle toward the high side of a sloped surface.
private struct UphillArrow: View {
    let direction: CGVector

    var body: some View {
        Image(systemName: "arrow.up")
            .font(.title2.weight(.bold))
            .foregroundStyle(.yellow)
            .shadow(color: .black.opacity(0.5), radius: 2)
            .rotationEffect(.radians(atan2(direction.dx, -direction.dy)))
            .offset(x: direction.dx * 44, y: direction.dy * 44)
            .accessibilityHidden(true)
    }
}
