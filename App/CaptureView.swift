import CaptureKit
import MeasureCore
import RealityKit
import SwiftData
import SwiftUI
import Storage

/// Flow 2: live AR view with plane grid, tracking hints and the shutter. On devices
/// without ARKit (the Simulator) it offers a sample capture instead.
struct CaptureView: View {
    let project: Project
    var onDone: (Capture?) -> Void

    private let tier = TierDetector.current()

    var body: some View {
        if tier == .unsupported {
            UnsupportedCaptureView(project: project, onDone: onDone)
        } else {
            LiveCaptureView(project: project, onDone: onDone)
        }
    }
}

private struct LiveCaptureView: View {
    let project: Project
    var onDone: (Capture?) -> Void

    @Environment(\.modelContext) private var context
    @State private var controller = CaptureController()
    @State private var error: String?
    @State private var shutterTick = 0
    @State private var pointTick = 0
    @State private var showPaywall = false
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .centimetres }

    var body: some View {
        ZStack {
            ARViewContainer(arView: controller.arView).ignoresSafeArea()
            LiveOverlay(controller: controller, unit: unit).ignoresSafeArea()
            if controller.tier == .precision { RangeRing(range: controller.depthRange) }
            VStack {
                hint
                Spacer()
                controls
            }
            .padding()
        }
        .onAppear { controller.start() }
        .onDisappear { controller.pause() }
        .sensoryFeedback(.impact, trigger: shutterTick)
        .sensoryFeedback(.selection, trigger: pointTick)
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .alert("Could not save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    /// Tracking problems first, then the coach steps: floor, then a wall (flow 1, step 4).
    private var hintText: String? {
        if let f = controller.failure { return f }
        if let t = controller.trackingMessage { return t }
        if !controller.hasFloor { return "Point at the floor and sweep slowly" }
        if !controller.hasWall && controller.tier == .surface { return "Now sweep across a wall" }
        return nil
    }

    @ViewBuilder private var hint: some View {
        if let text = hintText {
            Text(text)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.opacity)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var controls: some View {
        HStack {
            Button {
                onDone(nil)
            } label: {
                Image(systemName: "xmark")
                    .font(.title2.weight(.semibold))
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Close")
            Spacer()
            Button(action: shoot) {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4).frame(width: 78, height: 78)
                    Circle().fill(.white).frame(width: 64, height: 64)
                    if controller.isSaving { ProgressView().tint(.black) }
                }
                .opacity(controller.canCapture ? 1 : 0.4)
            }
            .disabled(!controller.canCapture)
            .accessibilityLabel("Take photo")
            Spacer()
            Button {
                if controller.addLivePoint() { pointTick += 1 }
            } label: {
                Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                    .frame(width: 56, height: 56)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .disabled(controller.reticle == nil)
            .opacity(controller.reticle == nil ? 0.4 : 1)
            .accessibilityLabel(controller.livePending.isEmpty ? "Add start point" : "Add end point")
            .contextMenu {
                Button("Undo last point", systemImage: "arrow.uturn.backward") { controller.undoLive() }
            }
        }
        .foregroundStyle(.white)
    }

    private func shoot() {
        // PAY-1: the shutter tap after the free captures opens the paywall.
        let used = (try? Store.countedCaptures(in: context)) ?? 0
        if !Purchases.shared.isPro && used >= Store.freeCaptureLimit {
            showPaywall = true
            return
        }
        shutterTick += 1
        let turns = displayRotation(for: Self.interfaceOrientation)
        Task {
            do {
                let frame = try await controller.capture(displayRotation: turns)
                let capture = try Store.add(frame.bundle, thumbnail: frame.thumbnail, to: project, in: context)
                // Live distances share the capture's world frame, so they carry over as-is.
                for (i, live) in controller.liveMeasurements.enumerated() {
                    let m = SavedMeasurement(result: live.result, points: live.points, colorIndex: i % Palette.colors.count)
                    context.insert(m)
                    m.capture = capture
                }
                try context.save()
                onDone(capture)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private static var interfaceOrientation: UIInterfaceOrientation {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation ?? .portrait
    }
}

/// Reticle and live distances drawn over the AR view (MEA-2).
private struct LiveOverlay: View {
    let controller: CaptureController
    let unit: LengthUnit

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for (i, m) in controller.liveMeasurements.enumerated() {
                    let color = Palette.color(i)
                    guard let a = controller.project(m.points[0]), let b = controller.project(m.points[1]) else { continue }
                    line(&ctx, a, b, color: color, dashed: false)
                    tag(&ctx, "\(ValueText.text(m.result, unit: unit)) · \(m.result.source.title)", at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 18))
                }
                if let start = controller.livePending.first, let a = controller.project(start.world) {
                    line(&ctx, a, center, color: .white, dashed: true)
                    if let r = controller.liveDraft {
                        tag(&ctx, "\(ValueText.text(r, unit: unit)) · \(r.source.title)", at: CGPoint(x: center.x, y: center.y - 44))
                    }
                }
                let ok = controller.reticle != nil
                let ring = Path(ellipseIn: CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28))
                ctx.stroke(ring, with: .color(ok ? .white : .white.opacity(0.4)), lineWidth: 2.5)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)),
                         with: .color(ok ? .white : .clear))
            }
        }
        .allowsHitTesting(false)
    }

    private func line(_ ctx: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, color: Color, dashed: Bool) {
        var p = Path()
        p.addLines([a, b])
        let style = StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [8, 6] : [])
        ctx.stroke(p, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: style.dash))
        ctx.stroke(p, with: .color(color), style: style)
    }

    private func tag(_ ctx: inout GraphicsContext, _ text: String, at p: CGPoint) {
        let t = ctx.resolve(Text(text).font(.callout.weight(.semibold)).foregroundStyle(.white))
        let s = t.measure(in: CGSize(width: 320, height: 60))
        let rect = CGRect(x: p.x - s.width / 2 - 10, y: p.y - s.height / 2 - 5, width: s.width + 20, height: s.height + 10)
        ctx.fill(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(.black.opacity(0.65)))
        ctx.draw(t, at: p)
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
    var onDone: (Capture?) -> Void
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
                Button("Close") { onDone(nil) }
            }
        }
    }

    private func add(withDepth: Bool) {
        let capture = try? SampleData.addCapture(to: project, withDepth: withDepth, in: context).0
        try? context.save()
        onDone(capture)
    }
}
