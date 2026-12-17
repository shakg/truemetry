import AVFoundation
import SwiftUI

/// Flow 1: two cards, then the camera permission prompt.
struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                card(symbol: "ruler", title: "Measurements you can trust",
                     text: "Every value shows where it came from and how sure it is, like 82.4 cm ± 1.1 cm.")
                    .tag(0)
                card(symbol: "camera.viewfinder", title: "Measure now or later",
                     text: "Take a photo of the room. Measure distances, heights, areas and angles on it any time.")
                    .tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            VStack(spacing: 12) {
                if page == 1 {
                    Text("Truemetry needs the camera to measure.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button {
                    if page == 0 {
                        withAnimation { page = 1 }
                    } else {
                        Task {
                            _ = await AVCaptureDevice.requestAccess(for: .video)
                            onFinish()
                        }
                    }
                } label: {
                    Text(page == 0 ? "Continue" : "Allow camera and start")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private func card(symbol: String, title: String, text: String) -> some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle().fill(.tint.opacity(0.12)).frame(width: 140, height: 140)
                Image(systemName: symbol).font(.system(size: 56)).foregroundStyle(.tint)
            }
            .accessibilityHidden(true)
            Text(title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }
}

#Preview {
    OnboardingView {}
}
