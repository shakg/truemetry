import MeasureCore
import Observation
import SwiftData
import SwiftUI
import Storage
import UIKit

enum PhotoLoader {
    static func orientation(_ quarterTurns: Int) -> UIImage.Orientation {
        [.up, .right, .down, .left][((quarterTurns % 4) + 4) % 4]
    }

    /// Decodes the photo off the main actor and returns it upright.
    static func load(_ data: Data, quarterTurns: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let img = UIImage(data: data)?.cgImage else { return nil }
            return UIImage(cgImage: img, scale: 1, orientation: orientation(quarterTurns)).preparingForDisplay()
        }.value
    }
}

enum EditorTool: String, CaseIterable, Identifiable {
    case distance, polyline, height, area, angle, surfaceAngle, note

    var id: String { rawValue }
    var kind: MeasurementKind? { MeasurementKind(rawValue: rawValue) }

    var title: String { kind?.title ?? "Note" }
    var symbol: String { kind?.symbol ?? "note.text" }

    /// Points after which the measurement completes by itself; nil means the user taps Done.
    var autoCompleteCount: Int? {
        switch self {
        case .distance, .height, .surfaceAngle: 2
        case .angle: 3
        case .note: 1
        case .polyline, .area: nil
        }
    }
}

/// State for measuring on a saved photo (flow 3). Works in sensor pixels; the view
/// converts to and from screen points through `display`.
@MainActor
@Observable
final class EditorModel {
    let capture: Capture
    private(set) var bundle: CaptureBundle?
    private(set) var image: UIImage?
    private(set) var snapper: Snapper?
    private(set) var loadError: String?

    var tool: EditorTool = .distance { didSet { draft = [] } }
    /// Points of the measurement being placed.
    private(set) var draft: [SnappedPoint] = []
    /// Plain-words refusal ("Can't measure here") or other notice; cleared after a moment.
    var notice: String?
    /// Measurement whose points show drag handles.
    var selectedID: UUID?
    /// Incremented on every snap, for the haptic tick.
    private(set) var snapTick = 0
    /// A resolved point waiting for note text.
    var pendingNote: ResolvedPoint?

    init(capture: Capture) {
        self.capture = capture
    }

    var display: DisplayRotation? { bundle?.meta.display }
    var camera: CameraModel? { bundle?.meta.camera }

    func load() async {
        guard bundle == nil else { return }
        do {
            let b = try capture.bundle()
            bundle = b
            snapper = b.resolver().map { Snapper(resolver: $0, radius: 30) }
            if let data = b.photo {
                image = await PhotoLoader.load(data, quarterTurns: b.meta.displayRotation)
                if image == nil { loadError = "The photo could not be opened." }
            } else {
                loadError = "The photo hasn't downloaded yet."
            }
        } catch {
            loadError = "This capture could not be opened (\(error.localizedDescription))."
        }
    }

    var measurements: [SavedMeasurement] { capture.sortedMeasurements }

    /// Existing points for snapping, with their source's sigma at their distance.
    private func existingPoints(excluding: (UUID, Int)? = nil) -> [ResolvedPoint] {
        guard let camera else { return [] }
        var out: [ResolvedPoint] = draft.map(\.point)
        for m in measurements {
            let model = ErrorModel.forSource(m.source == .lidar ? .lidar : .surface)
            for (i, w) in m.points.enumerated() where !(excluding?.0 == m.id && excluding?.1 == i) {
                let d = (w - camera.position).norm
                out.append(ResolvedPoint(world: w, source: m.source == .lidar ? .lidar : .surface,
                                         sigma: model.sigma(cameraDistance: d), cameraDistance: d))
            }
        }
        return out
    }

    /// Resolves a sensor pixel with snapping. `radius` is the snap radius in sensor pixels.
    func resolve(sensorPixel: Vec2, radius: Double, excluding: (UUID, Int)? = nil,
                 kind: MeasurementKind? = nil) -> Result<SnappedPoint, RefusalReason> {
        guard var s = snapper else { return .failure(.noSurface) }
        // Surface angles need each surface's orientation, so no snapping to points or edges.
        if (kind ?? tool.kind) == .surfaceAngle {
            return s.resolver.resolve(pixel: sensorPixel).map { SnappedPoint(point: $0, kind: .none) }
        }
        s.radius = radius
        return s.resolve(pixel: sensorPixel, existing: existingPoints(excluding: excluding))
    }

    func tap(sensorPixel: Vec2, radius: Double, context: ModelContext) {
        switch resolve(sensorPixel: sensorPixel, radius: radius) {
        case .failure(let reason):
            notice = "Can't measure here. \(reason.message)"
        case .success(let p):
            if p.kind != .none { snapTick += 1 }
            // Tapping the first point again closes an area.
            if tool == .area, draft.count >= 3, p.kind == .point, p.point.world == draft.first?.point.world {
                finish(context: context)
                return
            }
            draft.append(p)
            if tool == .note {
                pendingNote = p.point
                draft = []
            } else if let n = tool.autoCompleteCount, draft.count >= n {
                finish(context: context)
            }
        }
    }

    var canFinish: Bool {
        guard let kind = tool.kind, tool.autoCompleteCount == nil else { return false }
        return draft.count >= kind.minPoints
    }

    func undoDraftPoint() {
        if !draft.isEmpty { draft.removeLast() }
    }

    func cancelDraft() { draft = [] }

    func finish(context: ModelContext) {
        guard let kind = tool.kind else { return }
        let points = draft.map(\.point)
        draft = []
        switch MeasurementCalculator.compute(kind, points: points) {
        case .failure(let reason):
            notice = "Can't measure this. \(reason.message)"
        case .success(let r):
            let m = SavedMeasurement(result: r, points: points.map(\.world),
                                     colorIndex: measurements.count % Palette.colors.count)
            context.insert(m)
            m.capture = capture
            selectedID = m.id
            try? context.save()
        }
    }

    func addNote(text: String, context: ModelContext) {
        guard let p = pendingNote else { return }
        pendingNote = nil
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let note = Note(text: t, point: p.world)
        context.insert(note)
        note.capture = capture
        try? context.save()
    }

    /// Moves one point of a saved measurement and recomputes it. Returns false (and
    /// leaves the measurement unchanged) when the new point can't be measured.
    @discardableResult
    func move(_ m: SavedMeasurement, index: Int, to p: ResolvedPoint, context: ModelContext) -> Bool {
        guard let camera, let resolver = snapper?.resolver else { return false }
        var points: [ResolvedPoint] = m.points.map { w in
            // Recover each other point's sigma by re-resolving its pixel.
            if let px = camera.project(w), case .success(let r) = resolver.resolve(pixel: px),
               (r.world - w).norm < 0.02 {
                return r
            }
            let d = (w - camera.position).norm
            return ResolvedPoint(world: w, source: m.source == .lidar ? .lidar : .surface,
                                 sigma: ErrorModel.forSource(m.source).sigma(cameraDistance: d), cameraDistance: d)
        }
        guard points.indices.contains(index) else { return false }
        points[index] = p
        switch MeasurementCalculator.compute(m.kind, points: points) {
        case .failure(let reason):
            notice = "Can't measure this. \(reason.message)"
            return false
        case .success(let r):
            m.update(result: r, points: points.map(\.world))
            try? context.save()
            return true
        }
    }

    func noteSnap() { snapTick += 1 }
}
