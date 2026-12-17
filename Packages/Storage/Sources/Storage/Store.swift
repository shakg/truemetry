import Foundation
import SwiftData
import MeasureCore

public enum Store {
    public static let schema = Schema([Project.self, Capture.self, SavedMeasurement.self, Note.self])
    /// Days a deleted project or capture stays in Recently Deleted (PRJ-3).
    public static let retentionDays = 30
    public static let defaultProjectName = "My first project"

    /// Local store. CloudKit sync (SYN-1) is switched on in M2 with entitlements.
    public static func container(inMemory: Bool = false) throws -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Live projects, in list order.
    public static func projects(in context: ModelContext) throws -> [Project] {
        let all = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))
        return all.filter { $0.deletedAt == nil }
    }

    /// The most recently updated live project, or a new default one.
    @discardableResult
    public static func currentProject(in context: ModelContext) throws -> Project {
        if let p = try projects(in: context).max(by: { $0.updatedAt < $1.updatedAt }) { return p }
        let p = Project(name: defaultProjectName)
        context.insert(p)
        return p
    }

    public static func addProject(named name: String, in context: ModelContext) throws -> Project {
        let next = (try projects(in: context).map(\.sortIndex).max() ?? -1) + 1
        let p = Project(name: name, sortIndex: next)
        context.insert(p)
        return p
    }

    /// Moves a project to Recently Deleted.
    public static func softDelete(_ project: Project, now: Date = Date()) {
        project.deletedAt = now
    }

    public static func softDelete(_ capture: Capture, now: Date = Date()) {
        capture.deletedAt = now
        capture.project?.updatedAt = now
    }

    /// Permanently removes items deleted more than `retentionDays` ago.
    public static func purge(in context: ModelContext, now: Date = Date()) throws {
        let cutoff = now.addingTimeInterval(-Double(retentionDays) * 86_400)
        for p in try context.fetch(FetchDescriptor<Project>()) where (p.deletedAt ?? .distantFuture) < cutoff {
            context.delete(p)
        }
        for c in try context.fetch(FetchDescriptor<Capture>()) where (c.deletedAt ?? .distantFuture) < cutoff {
            context.delete(c)
        }
    }

    /// Adds a capture to a project.
    @discardableResult
    public static func add(_ bundle: CaptureBundle, thumbnail: Data?, to project: Project,
                           in context: ModelContext) throws -> Capture {
        let c = try Capture(bundle: bundle, thumbnail: thumbnail)
        context.insert(c)
        c.project = project
        project.updatedAt = Date()
        return c
    }
}
