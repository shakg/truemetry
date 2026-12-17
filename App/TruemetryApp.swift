import SwiftData
import SwiftUI
import Storage

@main
struct TruemetryApp: App {
    let container: ModelContainer

    init() {
        let shot = LaunchOptions.screenshot
        do {
            container = try Store.container(inMemory: shot != nil)
        } catch {
            fatalError("Could not open the store: \(error)")
        }
        let context = container.mainContext
        context.undoManager = UndoManager()
        if shot != nil { SampleData.seed(context) }
        try? Store.purge(in: context)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

/// Launch arguments used by CI to open a given screen with sample data:
/// `-screenshot onboarding|projects|editor|export`.
enum LaunchOptions {
    enum Screen: String {
        case onboarding, projects, editor, export
    }

    static let screenshot: Screen? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screenshot"), i + 1 < args.count else { return nil }
        return Screen(rawValue: args[i + 1])
    }()
}
