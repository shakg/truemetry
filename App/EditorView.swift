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

    /// Zoom and pan of the photo; two fingers move it, one finger measures.
    @State private var zoom: Double = 1
    @State private var offset: Vec2 = .zero
    @State private var gesture: GestureMode = .none
    @State private var detail: SavedMeasurement?
    @State private var listExpanded = true
    @State private var noteText = ""
    @State private var exporting = false

    /// Snap and handle radius in screen points (PRD: 44 pt hit targets).
    private let hitRadius: CGFloat = 22

    enum GestureMode: Equatable {
        case none
        /// A one-finger drag that started away from any handle: ignored.
        case idle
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

    private func viewport(in size: CGSize) -> Viewport? {
        guard let ds = model.display?.displaySize else { return nil }
        return Viewport(contentSize: ds, containerSize: Vec2(size.width, size.height), zoom: zoom, offset: offset)
    }

    private func frame(in size: CGSize) -> Frame? {
        guard let v = viewport(in: size) else { return nil }
        return Frame(origin: CGPoint(x: v.origin.x, y: v.origin.y), scale: v.scale, displaySize: v.contentSize,
                     bounds: CGRect(origin: .zero, size: size))
    }

    private func apply(_ v: Viewport) {
        zoom = v.zoom
        offset = v.offset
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
            .simultaneousGesture(dragGesture(f))
            .gesture(PinchGesture { factor, anchor in
                guard let v = viewport(in: size) else { return }
                apply(v.zoomed(by: factor, anchor: Vec2(anchor.x, anchor.y)))
            } ended: { settle(size) })
            .gesture(TwoFingerPanGesture { delta in
                guard let v = viewport(in: size) else { return }
                apply(v.panned(by: Vec2(delta.width, delta.height)))
            } ended: { settle(size) })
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

    /// One finger drags the selected measurement's handles; anything else is left to
    /// taps (measuring) and two-finger gestures (navigating).
    private func dragGesture(_ f: Frame) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                switch gesture {
                case .none:
                    if let (id, index) = handle(near: v.startLocation, f) {
                        gesture = .point(id: id, index: index, finger: v.location, candidate: nil)
                        updatePointDrag(v.location, f)
                    } else {
                        gesture = .idle
                    }
                case .idle:
                    break
                case .point:
                    updatePointDrag(v.location, f)
                }
            }
            .onEnded { _ in
                if case .point(let id, let index, _, let candidate) = gesture,
                   let m = model.measurements.first(where: { $0.id == id }), let candidate {
                    model.move(m, index: index, to: candidate.point, context: context)
                }
                gesture = .none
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

    /// After a gesture: keep the photo covering the view.
    private func settle(_ size: CGSize) {
        guard let v = viewport(in: size) else { return }
        withAnimation(.snappy) { apply(v.clamped()) }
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
        let project = { (w: Vec3) in screen(w, f) }
        for m in model.measurements {
            var world = m.points
            if case .point(let id, let index, _, let candidate) = gesture, id == m.id, let c = candidate,
               world.indices.contains(index) {
                world[index] = c.point.world
            }
            let handles = world.compactMap(project)
            guard handles.count == world.count, !handles.isEmpty else { continue }
            let selected = m.id == model.selectedID
            let color = Palette.color(m.colorIndex)
            let width = Palette.lineWidth(m.lineWidthIndex) * (selected ? 1.4 : 1)
            let labelAt = MeasureDrawing.shape(&ctx, kind: m.kind, points: world, project: project,
                                               color: color, width: width, dashed: m.kind == .surfaceAngle)
            for p in handles {
                MeasureDrawing.dot(&ctx, at: p, radius: selected ? 9 : 4, fill: selected ? .white : color,
                                   stroke: selected ? color : nil)
            }
            let text = "\(ValueText.text(m.shown, unit: unit)) · \(m.shown.source.title)"
            MeasureDrawing.label(&ctx, text: text, at: labelAt ?? handles[0], color: color, bounds: f.bounds)
        }
        for note in model.capture.notes ?? [] {
            guard let w = note.point, let p = screen(w, f) else { continue }
            MeasureDrawing.dot(&ctx, at: p, radius: 5, fill: .white, stroke: .black)
            MeasureDrawing.label(&ctx, text: note.text, at: CGPoint(x: p.x, y: p.y - 18), color: .white, bounds: f.bounds)
        }
        let draft = model.draft.map(\.point.world)
        if !draft.isEmpty, let kind = model.tool.kind {
            MeasureDrawing.shape(&ctx, kind: kind, points: draft, project: project, color: .white, width: 2.5, dashed: true)
            for p in draft.compactMap(project) {
                MeasureDrawing.dot(&ctx, at: p, radius: 6, fill: .white, stroke: .accentColor)
            }
        }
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
        case .circle: model.draft.count == 1 ? "Tap a second point on the edge" : "Tap a third point on the edge"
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
        ScrollView(.horizontal, showsIndicators: false) { toolButtons }
    }

    private var toolButtons: some View {
        HStack(spacing: 4) {
            ForEach(EditorTool.allCases) { tool in
                Button {
                    model.tool = tool
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.symbol).font(.system(size: 18))
                        Text(tool.title).font(.caption2)
                    }
                    .frame(minWidth: 52, minHeight: 48)
                    .padding(.horizontal, 2)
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
