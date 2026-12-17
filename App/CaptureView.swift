import CaptureKit
import MeasureCore
import RealityKit
import SwiftData
import SwiftUI
import Storage

/// How the camera was left.
enum CaptureExit {
    /// Close with nothing saved: back to wherever the camera was opened from.
    case cancel
    /// Done after saving photos: show the project.
    case finish
    /// Open this capture in the editor.
    case open(Capture)
}

/// Flow 2: live AR view with plane grid, tracking hints and the shutter. On devices
/// without ARKit (the Simulator) it offers a sample capture instead.
struct CaptureView: View {
    let project: Project
    var onDone: (CaptureExit) -> Void

    private let tier = TierDetector.current()

    var body: some View {
        if tier == .unsupported {
            UnsupportedCaptureView(project: project, onDone: onDone)
        } else {
            LiveCaptureView(project: project, onDone: onDone)
        }
    }
}

/// Creates the capture controller once. A `@State` default value is evaluated on every
/// init of the view struct, so `@State var controller = CaptureController()` built a new
/// ARView each time the parent redrew. Those extra ARViews are the likely cause of the
/// camera feed flickering and going black right after opening.
private struct LiveCaptureView: View {
    let project: Project
    var onDone: (CaptureExit) -> Void
    @State private var controller: CaptureController?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller {
                LiveCaptureScreen(controller: controller, project: project, onDone: onDone)
            }
        }
        .onAppear {
            if controller == nil { controller = CaptureController() }
        }
    }
}

/// Tools offered over the camera. Each stays selected until another is picked.
enum LiveTool: String, CaseIterable, Identifiable {
    case distance, polyline, height, area, angle, circle, level

    var id: String { rawValue }
    /// Nil for the spirit level, which reads the surface instead of placing points.
    var kind: MeasurementKind? { MeasurementKind(rawValue: rawValue) }
    var title: String { kind?.title ?? "Level" }
    var symbol: String { kind?.symbol ?? "level" }
}

/// Flow 2: live measuring over the AR view. Pick a tool, aim the centre, tap + for each
/// point. Save keeps the photo with every live measurement and stays here. Close (Done once a
/// photo is saved) returns to the project.
private struct LiveCaptureScreen: View {
    let controller: CaptureController
    let project: Project
    var onDone: (CaptureExit) -> Void

    @Environment(\.modelContext) private var context
    @State private var tool: LiveTool = .distance
    @State private var error: String?
    @State private var shutterTick = 0
    @State private var pointTick = 0
    @State private var showPaywall = false
    /// Photos saved in this session, newest last.
    @State private var saved: [Capture] = []
    @State private var savedToast = false
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .centimetres }

    var body: some View {
        ZStack {
            ARViewContainer(arView: controller.arView).ignoresSafeArea()
            LiveOverlay(controller: controller, unit: unit).ignoresSafeArea()
            if tool == .level { LevelArrow(state: levelState).ignoresSafeArea() }
            if controller.tier == .precision { RangeRing(range: controller.depthRange).offset(y: 70) }
            VStack(spacing: 12) {
                topBar
                Spacer()
                if tool == .level {
                    LevelPanel(state: levelState, unit: unit)
                } else if controller.canFinishLive {
                    finishBar
                }
                LiveToolPicker(tool: $tool)
                controls
            }
            .padding()
        }
        .onAppear {
            applyTool()
            controller.start()
        }
        .onDisappear { controller.pause() }
        .onChange(of: tool) { applyTool() }
        .sensoryFeedback(.impact, trigger: shutterTick)
        .sensoryFeedback(.selection, trigger: pointTick)
        .sensoryFeedback(.selection, trigger: controller.reticleSnapped) { _, snapped in snapped }
        .task(id: savedToast) {
            guard savedToast else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation { savedToast = false }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .alert("Could not save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var levelState: LevelState {
        LevelState(reticle: controller.reticle, hasDepth: controller.tier == .precision,
                   project: { controller.project($0) })
    }

    private func applyTool() {
        controller.levelMode = tool == .level
        if let kind = tool.kind { controller.tool = kind }
    }

    // MARK: Hints

    /// Tracking problems first, then the coach step, then what to do with the tool.
    private var hintText: String? {
        if let f = controller.failure { return f }
        if let t = controller.trackingMessage { return t }
        if tool == .level { return nil }  // the level panel says what to do
        if let n = controller.liveNotice { return "Can't measure this. \(n)" }
        if controller.reticle == nil {
            if !controller.hasFloor && controller.tier == .surface { return "Point at the floor and sweep slowly" }
            return controller.tier == .precision ? "No depth here. Aim at a surface closer than 5 m"
                                                 : "No surface here. Sweep slowly across it"
        }
        return toolHint
    }

    private var toolHint: String {
        let n = controller.livePending.count
        switch tool {
        case .distance, .height: return n == 0 ? "Aim at the start and tap +" : "Aim at the end and tap +"
        case .polyline: return n == 0 ? "Aim at the start and tap +" : "Add points, then tap Done"
        case .area: return n < 3 ? "Tap + at each corner" : "Add corners, or aim at the first one to close"
        case .angle:
            return ["Aim at the end of one side", "Aim at the corner", "Aim at the end of the other side"][min(n, 2)]
        case .circle: return ["Aim at the edge of the circle", "Aim at a second point on the edge",
                              "Aim at a third point on the edge"][min(n, 2)]
        case .level: return ""
        }
    }

    // MARK: Bars

    private var topBar: some View {
        HStack(alignment: .top) {
            if saved.isEmpty {
                roundButton("xmark", label: "Close") { onDone(.cancel) }
            } else {
                // After a save, leaving is finishing, not cancelling: back to the project.
                Button("Done") { onDone(.finish) }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(minWidth: 48, minHeight: 48)
                    .padding(.horizontal, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            Spacer()
            if let text = hintText {
                Text(text)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .accessibilityAddTraits(.updatesFrequently)
            }
            Spacer()
            roundButton("arrow.uturn.backward", label: "Undo") { controller.undoLive() }
                .disabled(controller.livePending.isEmpty && controller.liveMeasurements.isEmpty)
                .contextMenu {
                    Button("Clear all", systemImage: "trash", role: .destructive) { controller.clearLive() }
                }
        }
        .overlay(alignment: .top) {
            if savedToast, let last = saved.last {
                Button {
                    onDone(.open(last))
                } label: {
                    let n = last.measurements?.count ?? 0
                    Label("Saved with \(n) \(n == 1 ? "measurement" : "measurements") · Open", systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .offset(y: 56)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private var finishBar: some View {
        Button {
            controller.finishLive()
            pointTick += 1
        } label: {
            Text("Done").font(.headline).padding(.horizontal, 28).padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }

    private var controls: some View {
        HStack {
            lastSaved
            Spacer()
            Button {
                if controller.addLivePoint() { pointTick += 1 }
            } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4).frame(width: 78, height: 78)
                    Circle().fill(.white).frame(width: 64, height: 64)
                    Image(systemName: "plus").font(.title.weight(.bold)).foregroundStyle(.black)
                }
                .opacity(controller.reticle == nil || tool == .level ? 0.4 : 1)
            }
            .disabled(controller.reticle == nil || tool == .level)
            .accessibilityLabel(controller.livePending.isEmpty ? "Add start point" : "Add point")
            Spacer()
            Button(action: save) {
                ZStack {
                    Circle().fill(.ultraThinMaterial).frame(width: 56, height: 56)
                    if controller.isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "camera.fill").font(.title3.weight(.semibold))
                    }
                }
                .opacity(controller.canCapture ? 1 : 0.4)
            }
            .disabled(!controller.canCapture)
            .accessibilityLabel("Save photo with measurements")
        }
        .foregroundStyle(.white)
    }

    /// Thumbnail of the last photo saved here; opens it in the editor.
    @ViewBuilder private var lastSaved: some View {
        if let last = saved.last {
            Button { onDone(.open(last)) } label: {
                Thumbnail(data: last.thumbnail)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 2))
            }
            .accessibilityLabel("Open last saved photo")
        } else {
            Color.clear.frame(width: 56, height: 56)
        }
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
        }
        .foregroundStyle(.white)
        .accessibilityLabel(label)
    }

    // MARK: Save

    /// Saves the photo, its metadata and every live measurement, then stays on the camera.
    private func save() {
        // PAY-1: saving after the free captures opens the paywall.
        let used = (try? Store.countedCaptures(in: context)) ?? 0
        if !Purchases.shared.isPro && used >= Store.freeCaptureLimit {
            showPaywall = true
            return
        }
        shutterTick += 1
        let turns = displayRotation(for: Self.interfaceOrientation)
        let live = controller.liveMeasurements
        Task {
            do {
                let frame = try await controller.capture(displayRotation: turns)
                let capture = try Store.add(frame.bundle, thumbnail: frame.thumbnail, to: project, in: context)
                // Live measurements share the capture's world frame, so they carry over as-is.
                for (i, m) in live.enumerated() {
                    let item = SavedMeasurement(result: m.result, points: m.world, colorIndex: i % Palette.colors.count)
                    context.insert(item)
                    item.capture = capture
                }
                try context.save()
                saved.append(capture)
                withAnimation { savedToast = true }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private static var interfaceOrientation: UIInterfaceOrientation {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation ?? .portrait
    }
}

private struct LiveToolPicker: View {
    @Binding var tool: LiveTool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LiveTool.allCases) { t in
                    Button {
                        tool = t
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.symbol).font(.system(size: 17, weight: .semibold))
                            Text(t.title).font(.caption2.weight(.medium))
                        }
                        .frame(minWidth: 54, minHeight: 46)
                        .foregroundStyle(tool == t ? .black : .white)
                        .background(tool == t ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.title)
                    .accessibilityAddTraits(tool == t ? .isSelected : [])
                }
            }
            .padding(4)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Reticle, live measurements and the one being placed, drawn over the AR view (MEA-2).
private struct LiveOverlay: View {
    let controller: CaptureController
    let unit: LengthUnit

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            Canvas { ctx, size in
                let bounds = CGRect(origin: .zero, size: size)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let project = { (w: Vec3) in controller.project(w) }
                for (i, m) in controller.liveMeasurements.enumerated() {
                    let color = Palette.color(i)
                    let at = MeasureDrawing.shape(&ctx, kind: m.kind, points: m.world, project: project,
                                                  color: color, width: 3, dashed: false)
                    for p in m.world.compactMap(project) { MeasureDrawing.dot(&ctx, at: p, radius: 4, fill: color) }
                    if let at {
                        MeasureDrawing.label(&ctx, text: "\(ValueText.text(m.result, unit: unit)) · \(m.result.source.title)",
                                             at: at, color: color, bounds: bounds, font: .callout.weight(.semibold))
                    }
                }
                drawDraft(&ctx, center: center, bounds: bounds)
                let ok = controller.reticle != nil
                let r: CGFloat = controller.reticleSnapped ? 18 : 14
                let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
                ctx.stroke(ring, with: .color(.black.opacity(0.3)), lineWidth: 4.5)
                ctx.stroke(ring, with: .color(ok ? .white : .white.opacity(0.4)), lineWidth: 2.5)
                MeasureDrawing.dot(&ctx, at: center, radius: 3, fill: ok ? .white : .clear)
            }
        }
        .allowsHitTesting(false)
    }

    /// Pending points plus the reticle, dashed, with the running value above the reticle.
    private func drawDraft(_ ctx: inout GraphicsContext, center: CGPoint, bounds: CGRect) {
        let pending = controller.livePending
        guard !pending.isEmpty else { return }
        // The reticle is always drawn at the centre, even if its world point projects a
        // pixel off, so the dashed line meets the ring.
        let draft = controller.liveDraftPoints.map(\.world)
        let reticleWorld = controller.reticle?.world
        let snapped = controller.reticleSnapped
        let projectDraft = { (w: Vec3) -> CGPoint? in w == reticleWorld && !snapped ? center : controller.project(w) }
        MeasureDrawing.shape(&ctx, kind: controller.tool, points: draft, project: projectDraft,
                             color: .white, width: 3, dashed: true)
        for p in pending.compactMap({ controller.project($0.world) }) {
            MeasureDrawing.dot(&ctx, at: p, radius: 6, fill: .white, stroke: .accentColor)
        }
        if let r = controller.liveDraft {
            MeasureDrawing.label(&ctx, text: "\(ValueText.text(r, unit: unit)) · \(r.source.title)",
                                 at: CGPoint(x: center.x, y: center.y - 48), color: .white, bounds: bounds,
                                 font: .callout.weight(.semibold))
        }
    }
}

/// LiDAR range indicator: good at 0.5 to 3 m, warning beyond (CAP-2).
private struct RangeRing: View {
    let range: CaptureController.DepthRange

    var body: some View {
        let (color, text): (Color, String?) = switch range {
        case .good(let d): (.green, String(format: "%.1f m", d))
        case .tooClose: (.orange, "Too close")
        case .tooFar(let d): (.orange, String(format: "%.1f m · less accurate", d))
        case .none: (.white.opacity(0.6), nil)
        }
        VStack(spacing: 8) {
            Circle().strokeBorder(color, lineWidth: 3).frame(width: 64, height: 64)
            if let text {
                Text(text).font(.caption.weight(.semibold)).foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.4), in: Capsule())
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(text ?? "No depth")
    }
}

private struct ARViewContainer: UIViewRepresentable {
    let arView: ARView
    func makeUIView(context: Context) -> ARView { arView }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

private struct UnsupportedCaptureView: View {
    let project: Project
    var onDone: (CaptureExit) -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("AR isn't available here", systemImage: "arkit")
            } description: {
                Text("This device can't run ARKit. You can still try the editor on a sample photo of a room.")
            } actions: {
                Button("Add sample capture (LiDAR)") { add(withDepth: true) }
                    .buttonStyle(.borderedProminent)
                Button("Add sample capture (Surface)") { add(withDepth: false) }
            }
            .toolbar {
                Button("Close") { onDone(.cancel) }
            }
        }
    }

    private func add(withDepth: Bool) {
        let capture = try? SampleData.addCapture(to: project, withDepth: withDepth, in: context).0
        try? context.save()
        onDone(capture.map(CaptureExit.open) ?? .cancel)
    }
}
