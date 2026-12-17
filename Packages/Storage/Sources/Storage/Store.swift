import Foundation
import SwiftData
import MeasureCore

public enum Store {
    public static let schema = Schema([Project.self, Capture.self, SavedMeasurement.self, Note.self])
    /// Days a deleted project or capture stays in Recently Deleted (PRJ-3).
    public static let retentionDays = 30
    public static let defaultProjectName = "My first project"

    public static let cloudContainerID = "iCloud.app.truemetry.Truemetry"
    /// Free tier: captures allowed before Pro (PAY-1).
    public static let freeCaptureLimit = 3

    /// - Parameter cloudSync: sync through the CloudKit private database (SYN-1). Needs the
    ///   iCloud entitlement; without it, pass false.
    public static func container(inMemory: Bool = false, cloudSync: Bool = false) throws -> ModelContainer {
        let db: ModelConfiguration.CloudKitDatabase = cloudSync && !inMemory ? .private(cloudContainerID) : .none
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: db)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Captures that count toward the free limit: every real capture still stored,
    /// including Recently Deleted, so deleting doesn't reset the count.
    public static func countedCaptures(in context: ModelContext) throws -> Int {
        try context.fetch(FetchDescriptor<Capture>()).filter { !$0.isSample }.count
    }

    /// Bytes used by all captures (SYN-4).
    public static func bytesUsed(in context: ModelContext) throws -> Int {
        try context.fetch(FetchDescriptor<Capture>()).reduce(0) { $0 + $1.byteSize }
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
