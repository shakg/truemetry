import MeasureCore
import SwiftData
import SwiftUI
import Storage

/// Home: projects with search and a large capture button (PRJ-1).
struct ProjectsView: View {
    var onCapture: (Project) -> Void

    @Environment(\.modelContext) private var context
    private static let live: Predicate<Project> = #Predicate { $0.deletedAt == nil }
    private static let order: [SortDescriptor<Project>] = [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]
    @Query(filter: live, sort: order) private var projects: [Project]
    @State private var search = ""
    @State private var naming: NameRequest?
    @State private var showSettings = false
    @State private var showDeleted = false

    var body: some View {
        projectList
            .overlay { emptyState }
            .searchable(text: $search, prompt: "Projects and labels")
            .navigationTitle("Projects")
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom) { captureButton }
            .nameAlert(request: $naming, onSave: save)
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showDeleted) { RecentlyDeletedView() }
    }

    private var projectList: some View {
        List {
            ForEach(filtered) { project in
                row(project)
            }
            .onMove { from, to in
                if search.isEmpty { move(from: from, to: to) }
            }
        }
    }

    private func row(_ project: Project) -> some View {
        NavigationLink(value: project) {
            ProjectRow(project: project)
        }
        .contextMenu {
            Button("Rename", systemImage: "pencil") { naming = .rename(project) }
            Button("Delete", systemImage: "trash", role: .destructive) { Store.softDelete(project) }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { Store.softDelete(project) }
            Button("Rename", systemImage: "pencil") { naming = .rename(project) }.tint(.indigo)
        }
    }

    @ViewBuilder private var emptyState: some View {
        if projects.isEmpty {
            ContentUnavailableView("No projects", systemImage: "folder",
                                   description: Text("Tap Capture to start your first project."))
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }

    private var captureButton: some View {
        Button {
            if let p = try? Store.currentProject(in: context) { onCapture(p) }
        } label: {
            Label("Capture", systemImage: "camera.fill")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private func save(_ request: NameRequest, _ name: String) {
        switch request {
        case .create:
            _ = try? Store.addProject(named: name, in: context)
        case .rename(let p):
            p.name = name
            p.updatedAt = Date()
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button("Recently Deleted", systemImage: "trash") { showDeleted = true }
                Button("Settings", systemImage: "gear") { showSettings = true }
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel("More")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("New project", systemImage: "folder.badge.plus") { naming = .create }
        }
    }

    private var filtered: [Project] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return projects }
        return projects.filter { p in
            p.name.localizedStandardContains(q) || p.sortedCaptures.contains { c in
                (c.measurements ?? []).contains { $0.label.localizedStandardContains(q) }
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var list = projects
        list.move(fromOffsets: source, toOffset: destination)
        for (i, p) in list.enumerated() { p.sortIndex = i }
    }
}

private struct ProjectRow: View {
    let project: Project

    private func subtitle(_ n: Int) -> String {
        let noun = n == 1 ? "capture" : "captures"
        let date = project.updatedAt.formatted(date: .abbreviated, time: .omitted)
        return "\(n) \(noun) · \(date)"
    }

    var body: some View {
        let captures = project.sortedCaptures
        HStack(spacing: 12) {
            Thumbnail(data: captures.first?.thumbnail)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name).font(.headline)
                Text(subtitle(captures.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct Thumbnail: View {
    let data: Data?

    var body: some View {
        if let data, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Rectangle().fill(.quaternary)
                .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
        }
    }
}

enum NameRequest: Identifiable {
    case create
    case rename(Project)

    var id: String {
        switch self {
        case .create: "create"
        case .rename(let p): p.id.uuidString
        }
    }

    var title: String {
        switch self {
        case .create: "New project"
        case .rename: "Rename project"
        }
    }

    var initial: String {
        switch self {
        case .create: ""
        case .rename(let p): p.name
        }
    }
}

private struct NameAlert: ViewModifier {
    @Binding var request: NameRequest?
    var onSave: (NameRequest, String) -> Void
    @State private var text = ""

    func body(content: Content) -> some View {
        content
            .alert(request?.title ?? "", isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } })) {
                TextField("Name", text: $text)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = text.trimmingCharacters(in: .whitespaces)
                    if let request, !name.isEmpty { onSave(request, name) }
                }
            }
            .onChange(of: request?.id) { text = request?.initial ?? "" }
    }
}

extension View {
    func nameAlert(request: Binding<NameRequest?>, onSave: @escaping (NameRequest, String) -> Void) -> some View {
        modifier(NameAlert(request: request, onSave: onSave))
    }
}

/// PRJ-3: deleted projects and captures stay here for 30 days.
struct RecentlyDeletedView: View {
    @Environment(\.dismiss) private var dismiss
    private static let deletedProjects: Predicate<Project> = #Predicate { $0.deletedAt != nil }
    private static let deletedCaptures: Predicate<Capture> = #Predicate { $0.deletedAt != nil }
    @Query(filter: deletedProjects, sort: [SortDescriptor<Project>(\.deletedAt, order: .reverse)])
    private var projects: [Project]
    @Query(filter: deletedCaptures, sort: [SortDescriptor<Capture>(\.deletedAt, order: .reverse)])
    private var captures: [Capture]

    var body: some View {
        NavigationStack {
            List {
                if !projects.isEmpty {
                    Section("Projects") {
                        ForEach(projects) { p in
                            row(title: p.name, deletedAt: p.deletedAt) { p.deletedAt = nil }
                        }
                    }
                }
                if !captures.isEmpty {
                    Section("Captures") {
                        ForEach(captures) { c in
                            row(title: "\(c.project?.name ?? "Capture") · \(c.createdAt.formatted(date: .abbreviated, time: .shortened))",
                                deletedAt: c.deletedAt) { c.deletedAt = nil }
                        }
                    }
                }
            }
            .overlay {
                if projects.isEmpty && captures.isEmpty {
                    ContentUnavailableView("Nothing deleted", systemImage: "trash",
                                           description: Text("Deleted items stay here for \(Store.retentionDays) days."))
                }
            }
            .navigationTitle("Recently Deleted")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func row(title: String, deletedAt: Date?, restore: @escaping () -> Void) -> some View {
        let left = max(0, Store.retentionDays - Calendar.current.dateComponents([.day], from: deletedAt ?? Date(), to: Date()).day!)
        return HStack {
            VStack(alignment: .leading) {
                Text(title)
                Text("\(left) days left").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Restore", action: restore).buttonStyle(.bordered)
        }
    }
}
