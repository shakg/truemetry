import MeasureCore
import SwiftData
import SwiftUI
import Storage

/// Flow 3: measure on a saved photo with snapping, a loupe while dragging, and a
/// measurement list. Every value shows its source badge and ±.
struct EditorView: View {
    @State private var model: EditorModel
    @Environment(\.modelContext) private var context
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw

    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var gesture: GestureMode = .none
    @State private var detail: SavedMeasurement?
    @State private var listExpanded = true
    @State private var noteText = ""
    @State private var exporting = false

    /// Snap and handle radius in screen points (PRD: 44 pt hit targets).
    private let hitRadius: CGFloat = 22

    enum GestureMode: Equatable {
        case none
        case pan
        case point(id: UUID, index: Int, finger: CGPoint, candidate: SnappedPoint?)
    }

    init(capture: Capture) {
        _model = State(initialValue: EditorModel(capture: capture))
    }

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .centimetres }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                photoArea(size: geo.size)
            }
            .background(Color.black)
            .clipped()
            bottomPanel
        }
        .navigationTitle(model.capture.createdAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Export", systemImage: "square.and.arrow.up") { exporting = true }
                    .disabled(model.capture.project == nil)
                Button("Undo", systemImage: "arrow.uturn.backward") { context.undoManager?.undo() }
                    .disabled(!(context.undoManager?.canUndo ?? false))
                Button("Redo", systemImage: "arrow.uturn.forward") { context.undoManager?.redo() }
                    .disabled(!(context.undoManager?.canRedo ?? false))
            }
        }
        .task { await model.load() }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            model.notice = nil
        }
        .sensoryFeedback(.selection, trigger: model.snapTick)
        .sheet(isPresented: $exporting) {
            if let project = model.capture.project { ExportView(project: project, capture: model.capture) }
        }
        .sheet(item: $detail) { m in
            MeasurementDetailView(measurement: m)
                .presentationDetents([.medium, .large])
        }
        .alert("Note", isPresented: Binding(get: { model.pendingNote != nil }, set: { if !$0 { model.pendingNote = nil } })) {
            TextField("Text", text: $noteText)
            Button("Cancel", role: .cancel) { noteText = "" }
            Button("Add") {
                model.addNote(text: noteText, context: context)
                noteText = ""
            }
        }
    }

    // MARK: Photo and overlay

    private struct Frame {
        var origin: CGPoint
        /// Screen points per display pixel.
        var scale: CGFloat
        var displaySize: Vec2
        /// Visible canvas.
        var bounds: CGRect

        func screen(_ d: Vec2) -> CGPoint { CGPoint(x: origin.x + d.x * scale, y: origin.y + d.y * scale) }
        func display(_ p: CGPoint) -> Vec2 { Vec2((p.x - origin.x) / scale, (p.y - origin.y) / scale) }
    }

    private func frame(in size: CGSize) -> Frame? {
        guard let ds = model.display?.displaySize else { return nil }
        let fit = min(size.width / ds.x, size.height / ds.y)
        let s = fit * zoom
        let origin = CGPoint(x: size.width / 2 - ds.x * s / 2 + offset.width,
                             y: size.height / 2 - ds.y * s / 2 + offset.height)
        return Frame(origin: origin, scale: s, displaySize: ds, bounds: CGRect(origin: .zero, size: size))
    }

    private func screen(_ world: Vec3, _ f: Frame) -> CGPoint? {
        guard let camera = model.camera, let display = model.display, let px = camera.project(world) else { return nil }
        return f.screen(display.toDisplay(px))
    }

    private func sensor(_ p: CGPoint, _ f: Frame) -> Vec2? {
        model.display.map { $0.toSensor(f.display(p)) }
    }

    @ViewBuilder
    private func photoArea(size: CGSize) -> some View {
        if let image = model.image, let f = frame(in: size) {
            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: f.displaySize.x * f.scale, height: f.displaySize.y * f.scale)
                    .position(x: f.origin.x + f.displaySize.x * f.scale / 2, y: f.origin.y + f.displaySize.y * f.scale / 2)
                    .accessibilityLabel("Photo")
                Canvas { ctx, _ in draw(in: &ctx, f) }
                    .allowsHitTesting(false)
                if case .point(_, _, let finger, let candidate) = gesture {
                    let center = candidate.flatMap { c in screen(c.point.world, f) } ?? finger
                    Loupe(image: image, displaySize: f.displaySize, center: f.display(center), scale: f.scale * 3)
                        .position(x: min(max(finger.x, 70), size.width - 70), y: max(finger.y - 120, 70))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in tap(v.location, f) })
            .simultaneousGesture(dragGesture(f, size: size))
            .simultaneousGesture(magnifyGesture(size: size))
            .overlay(alignment: .top) { noticeBanner }
        } else if let error = model.loadError {
            ContentUnavailableView("Can't open photo", systemImage: "photo.badge.exclamationmark", description: Text(error))
                .foregroundStyle(.white)
        } else {
            ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var noticeBanner: some View {
        if let notice = model.notice {
            Label(notice, systemImage: "hand.raised.fill")
                .font(.callout)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding()
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func tap(_ location: CGPoint, _ f: Frame) {
        guard let px = sensor(location, f) else { return }
        model.tap(sensorPixel: px, radius: Double(hitRadius / f.scale), context: context)
    }

    private func dragGesture(_ f: Frame, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                switch gesture {
                case .none:
                    if let (id, index) = handle(near: v.startLocation, f) {
                        gesture = .point(id: id, index: index, finger: v.location, candidate: nil)
                        updatePointDrag(v.location, f)
                    } else {
                        gesture = .pan
                    }
                case .pan:
                    offset = CGSize(width: baseOffset.width + v.translation.width,
                                    height: baseOffset.height + v.translation.height)
                case .point:
                    updatePointDrag(v.location, f)
                }
            }
            .onEnded { _ in
                if case .point(let id, let index, _, let candidate) = gesture,
                   let m = model.measurements.first(where: { $0.id == id }) {
                    if let candidate {
                        model.move(m, index: index, to: candidate.point, context: context)
                    }
                }
                gesture = .none
                clampOffset(size: size)
                baseOffset = offset
            }
    }

    private func updatePointDrag(_ location: CGPoint, _ f: Frame) {
        guard case .point(let id, let index, _, let old) = gesture, let px = sensor(location, f) else { return }
        let kind = model.measurements.first { $0.id == id }?.kind ?? .distance
        let result = model.resolve(sensorPixel: px, radius: Double(hitRadius / f.scale), excluding: (id, index), kind: kind)
        let candidate = try? result.get()
        if let candidate, candidate.kind != .none, candidate.point.world != old?.point.world { model.noteSnap() }
        if case .failure(let reason) = result { model.notice = "Can't measure here. \(reason.message)" } else { model.notice = nil }
        gesture = .point(id: id, index: index, finger: location, candidate: candidate)
    }

    private func magnifyGesture(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { v in zoom = min(max(baseZoom * v.magnification, 1), 10) }
            .onEnded { _ in
                baseZoom = zoom
                clampOffset(size: size)
                baseOffset = offset
            }
    }

    private func clampOffset(size: CGSize) {
        guard let ds = model.display?.displaySize else { return }
        let fit = min(size.width / ds.x, size.height / ds.y)
        let w = ds.x * fit * zoom, h = ds.y * fit * zoom
        let mx = max(0, (w - size.width) / 2), my = max(0, (h - size.height) / 2)
        withAnimation(.snappy) {
            offset = CGSize(width: min(max(offset.width, -mx), mx), height: min(max(offset.height, -my), my))
        }
    }

    /// Handle of the selected measurement under a screen point.
    private func handle(near p: CGPoint, _ f: Frame) -> (UUID, Int)? {
        guard let m = model.measurements.first(where: { $0.id == model.selectedID }) else { return nil }
        for (i, w) in m.points.enumerated() {
            if let s = screen(w, f), hypot(s.x - p.x, s.y - p.y) <= hitRadius * 1.5 { return (m.id, i) }
        }
        return nil
    }

    private func draw(in ctx: inout GraphicsContext, _ f: Frame) {
        for m in model.measurements {
            var world = m.points
            if case .point(let id, let index, _, let candidate) = gesture, id == m.id, let c = candidate,
               world.indices.contains(index) {
                world[index] = c.point.world
            }
            let handles = world.compactMap { screen($0, f) }
            if m.kind == .height, world.count == 2 {
                // Show what is measured: the vertical rise above the first point, plus a
                // dashed guide to the second point.
                let top = Vec3(world[0].x, world[1].y, world[0].z)
                if let a = screen(top, f), let b = screen(world[1], f) {
                    var guide = Path()
                    guide.addLines([a, b])
                    ctx.stroke(guide, with: .color(Palette.color(m.colorIndex).opacity(0.8)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                }
                world[1] = top
            }
            let pts = world.compactMap { screen($0, f) }
            guard pts.count == world.count, !pts.isEmpty else { continue }
            let selected = m.id == model.selectedID
            let color = Palette.color(m.colorIndex)
            let width = Palette.lineWidth(m.lineWidthIndex) * (selected ? 1.4 : 1)
            drawShape(in: &ctx, kind: m.kind, pts: pts, color: color, width: width, dashed: m.kind == .surfaceAngle)
            for p in handles {
                let r: CGFloat = selected ? 9 : 4
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                ctx.fill(dot, with: .color(selected ? .white : color))
                if selected { ctx.stroke(dot, with: .color(color), lineWidth: 3) }
            }
            let text = "\(ValueText.text(m.shown, unit: unit)) · \(m.shown.source.title)"
            label(in: &ctx, text: text, at: labelPoint(m.kind, pts), color: color, bounds: f.bounds)
        }
        for note in model.capture.notes ?? [] {
            guard let w = note.point, let p = screen(w, f) else { continue }
            let pin = Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
            ctx.fill(pin, with: .color(.white))
            ctx.stroke(pin, with: .color(.black), lineWidth: 2)
            label(in: &ctx, text: note.text, at: CGPoint(x: p.x, y: p.y - 18), color: .white, bounds: f.bounds)
        }
        let draft = model.draft.compactMap { screen($0.point.world, f) }
        if !draft.isEmpty, let kind = model.tool.kind {
            drawShape(in: &ctx, kind: kind, pts: draft, color: .white, width: 2.5, dashed: true)
            for p in draft {
                let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
                ctx.fill(dot, with: .color(.white))
                ctx.stroke(dot, with: .color(.accentColor), lineWidth: 2)
            }
        }
    }

    private func drawShape(in ctx: inout GraphicsContext, kind: MeasurementKind, pts: [CGPoint],
                           color: Color, width: CGFloat, dashed: Bool) {
        var path = Path()
        path.addLines(pts)
        if kind == .area, pts.count >= 3 {
            path.closeSubpath()
            ctx.fill(path, with: .color(color.opacity(0.2)))
        }
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dashed ? [8, 6] : [])
        ctx.stroke(path, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: width + 2, lineCap: .round, lineJoin: .round, dash: style.dash))
        ctx.stroke(path, with: .color(color), style: style)
    }

    private func labelPoint(_ kind: MeasurementKind, _ pts: [CGPoint]) -> CGPoint {
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        switch kind {
        case .angle where pts.count == 3: return CGPoint(x: pts[1].x, y: pts[1].y - 28)
        case .area:
            let n = CGFloat(pts.count)
            return CGPoint(x: pts.map(\.x).reduce(0, +) / n, y: pts.map(\.y).reduce(0, +) / n)
        default:
            let i = max(0, pts.count / 2 - 1)
            // Sit just above the line so it stays visible.
            let m = pts.count >= 2 ? mid(pts[i], pts[i + 1]) : pts[0]
            return CGPoint(x: m.x, y: m.y - 18)
        }
    }

    private func label(in ctx: inout GraphicsContext, text: String, at point: CGPoint, color: Color, bounds: CGRect) {
        let t = ctx.resolve(Text(text).font(.caption.weight(.semibold)).foregroundStyle(.white))
        let s = t.measure(in: CGSize(width: 320, height: 60))
        // Keep the whole label on screen.
        let hw = s.width / 2 + 10, hh = s.height / 2 + 6
        let p = CGPoint(x: min(max(point.x, bounds.minX + hw), max(bounds.minX + hw, bounds.maxX - hw)),
                        y: min(max(point.y, bounds.minY + hh), max(bounds.minY + hh, bounds.maxY - hh)))
        let rect = CGRect(x: p.x - s.width / 2 - 8, y: p.y - s.height / 2 - 4, width: s.width + 16, height: s.height + 8)
        ctx.fill(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(.black.opacity(0.7)))
        ctx.stroke(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(color), lineWidth: 1.5)
        ctx.draw(t, at: p)
    }

    // MARK: Bottom panel

    private var bottomPanel: some View {
        VStack(spacing: 8) {
            if model.tool.autoCompleteCount == nil, !model.draft.isEmpty {
                draftBar
            } else if !model.draft.isEmpty {
                Text(draftHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !model.measurements.isEmpty { measurementList }
            toolPicker
        }
        .padding(.top, 8)
        .padding(.horizontal)
        .padding(.bottom, 4)
        .background(.bar)
    }

    private var draftHint: String {
        switch model.tool {
        case .angle: model.draft.count == 1 ? "Tap the corner" : "Tap the end of the second side"
        case .surfaceAngle: "Tap the second surface"
        default: "Tap the second point"
        }
    }

    private var draftBar: some View {
        HStack {
            Button("Cancel", role: .cancel) { model.cancelDraft() }
            Spacer()
            Button("Remove point", systemImage: "arrow.uturn.backward") { model.undoDraftPoint() }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Spacer()
            Button("Done") { model.finish(context: context) }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canFinish)
        }
    }

    private var measurementList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.snappy) { listExpanded.toggle() }
            } label: {
                HStack {
                    Text("\(model.measurements.count) \(model.measurements.count == 1 ? "measurement" : "measurements")")
                        .font(.footnote.weight(.semibold))
                    Spacer()
                    Image(systemName: listExpanded ? "chevron.down" : "chevron.up")
                }
                .foregroundStyle(.secondary)
                .frame(minHeight: 28)
            }
            .buttonStyle(.plain)
            if listExpanded {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.measurements) { m in
                            MeasurementRow(measurement: m, unit: unit)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .background(m.id == model.selectedID ? Color.accentColor.opacity(0.12) : .clear,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .onTapGesture {
                                    if model.selectedID == m.id { detail = m } else { model.selectedID = m.id }
                                }
                                .accessibilityAction(named: "Edit") { detail = m }
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
    }

    private var toolPicker: some View {
        HStack(spacing: 4) {
            ForEach(EditorTool.allCases) { tool in
                Button {
                    model.tool = tool
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.symbol).font(.system(size: 18))
                        Text(tool.title).font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(model.tool == tool ? Color.accentColor : .secondary)
                    .background(model.tool == tool ? Color.accentColor.opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
            }
        }
    }
}

/// Magnifier shown while dragging a point (MEA-3).
private struct Loupe: View {
    let image: UIImage
    let displaySize: Vec2
    /// Point to centre, in display pixels.
    let center: Vec2
    /// Screen points per display pixel inside the loupe.
    let scale: CGFloat
    var size: CGFloat = 120

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .frame(width: displaySize.x * scale, height: displaySize.y * scale)
            .offset(x: size / 2 - center.x * scale, y: size / 2 - center.y * scale)
            .frame(width: size, height: size, alignment: .topLeading)
            .clipShape(Circle())
            .overlay {
                ZStack {
                    Rectangle().fill(.white).frame(width: 1.5, height: 24)
                    Rectangle().fill(.white).frame(width: 24, height: 1.5)
                }
                .shadow(radius: 1)
            }
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(radius: 6)
    }
}
