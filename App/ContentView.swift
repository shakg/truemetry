import SwiftUI
import MeasureCore
import CaptureKit

struct ContentView: View {
    private let tier = TierDetector.current()

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "ruler")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                Text("Measurements you can trust")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Label(tierText, systemImage: tierSymbol)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                } label: {
                    Label("Capture", systemImage: "camera.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(tier == .unsupported)
                Text("MeasureCore \(MeasureCore.version)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .navigationTitle("Truemetry")
        }
    }

    private var tierText: String {
        switch tier {
        case .precision: "Precision mode (LiDAR)"
        case .surface: "Surface mode"
        case .unsupported: "AR not available on this device"
        }
    }

    private var tierSymbol: String {
        switch tier {
        case .precision: "sensor.tag.radiowaves.forward"
        case .surface: "square.grid.3x3"
        case .unsupported: "exclamationmark.triangle"
        }
    }
}

#Preview {
    ContentView()
}
