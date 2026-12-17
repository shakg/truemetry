import SwiftData
import SwiftUI
import Storage

struct RootView: View {
    @AppStorage("didOnboard") private var didOnboard = false
    @Environment(\.modelContext) private var context
    @State private var path = NavigationPath()
    @State private var captureProject: Project?
    @State private var showPaywall = LaunchOptions.screenshot == .paywall

    var body: some View {
        if showOnboarding {
            OnboardingView {
                didOnboard = true
                captureProject = try? Store.currentProject(in: context)
            }
        } else {
            NavigationStack(path: $path) {
                ProjectsView(onCapture: { captureProject = $0 })
                    .navigationDestination(for: Project.self) { project in
                        ProjectView(project: project, onCapture: { captureProject = $0 })
                    }
                    .navigationDestination(for: Capture.self) { capture in
                        EditorView(capture: capture)
                    }
            }
            .fullScreenCover(item: $captureProject) { project in
                CaptureView(project: project) { exit in
                    captureProject = nil
                    var p = NavigationPath()
                    p.append(project)
                    switch exit {
                    case .cancel: return
                    case .finish: break
                    case .open(let capture): p.append(capture)
                    }
                    path = p
                }
            }
            .task { openScreenshotTarget() }
            .sheet(isPresented: $showPaywall) { PaywallView() }
        }
    }

    private var showOnboarding: Bool {
        switch LaunchOptions.screenshot {
        case .onboarding: true
        case .some: false
        case nil: !didOnboard
        }
    }

    private func openScreenshotTarget() {
        guard let shot = LaunchOptions.screenshot, shot == .editor || shot == .export,
              let project = try? Store.projects(in: context).first,
              let capture = project.sortedCaptures.first else { return }
        var p = NavigationPath()
        p.append(project)
        if shot == .editor { p.append(capture) }
        path = p
    }
}
