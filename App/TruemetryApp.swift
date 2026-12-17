import SwiftData
import SwiftUI
import Storage

@main
struct TruemetryApp: App {
    let container: ModelContainer

    init() {
        let shot = LaunchOptions.screenshot
        container = Self.makeContainer(inMemory: shot != nil)
        let context = container.mainContext
        context.undoManager = UndoManager()
        if shot != nil { SampleData.seed(context) }
        try? Store.purge(in: context)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .task { await Purchases.shared.start() }
        }
        .modelContainer(container)
    }

    /// CloudKit sync when the user hasn't turned it off (SYN-1). The Simulator build is
    /// unsigned, so it has no iCloud entitlement and stays local.
    private static func makeContainer(inMemory: Bool) -> ModelContainer {
        #if targetEnvironment(simulator)
        let cloud = false
        #else
        let cloud = UserDefaults.standard.object(forKey: SyncSettings.enabledKey) as? Bool ?? true
        #endif
        if let c = try? Store.container(inMemory: inMemory, cloudSync: cloud) { return c }
        do {
            return try Store.container(inMemory: inMemory, cloudSync: false)
        } catch {
            fatalError("Could not open the store: \(error)")
        }
    }
}

enum SyncSettings {
    static let enabledKey = "iCloudSync"
}

/// Launch arguments used by CI to open a given screen with sample data:
/// `-screenshot onboarding|projects|editor|export|paywall`.
enum LaunchOptions {
    enum Screen: String {
        case onboarding, projects, editor, export, paywall
    }

    static let screenshot: Screen? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screenshot"), i + 1 < args.count else { return nil }
        return Screen(rawValue: args[i + 1])
    }()
}
