import MeasureCore
import SwiftData
import SwiftUI
import Storage

/// Captures in one project (PRJ-2).
struct ProjectView: View {
    let project: Project
    var onCapture: (Project) -> Void
    @State private var naming: NameRequest?
    @State private var exporting = LaunchOptions.screenshot == .export
    /// Multi-select mode for bulk delete.
    @State private var selecting = false
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var confirmingDelete = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let captures = project.sortedCaptures
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(captures) { capture in
                    if selecting {
                        let isSelected = selection.contains(capture.persistentModelID)
                        Button {
                            toggle(capture)
                        } label: {
                            CaptureCell(capture: capture, selected: isSelected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        NavigationLink(value: capture) {
                            CaptureCell(capture: capture)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Select", systemImage: "checkmark.circle") {
                                selection = [capture.persistentModelID]
                                selecting = true
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { Store.softDelete(capture) }
                        }
                    }
                }
            }
            .padding()
        }
        .overlay {
            if captures.isEmpty {
                ContentUnavailableView("No captures yet", systemImage: "camera",
                                       description: Text("Tap Measure to open the camera and measure live."))
            }
        }
        .navigationTitle(selecting ? selectionTitle : project.name)
        .navigationBarBackButtonHidden(selecting)
        .toolbar {
            if selecting {
                ToolbarItem(placement: .topBarLeading) {
                    let all = Set(captures.map(\.persistentModelID))
                    Button(selection == all ? "Deselect All" : "Select All") {
                        selection = selection == all ? [] : all
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { endSelecting() }.fontWeight(.semibold)
                }
            } else {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Select", systemImage: "checkmark.circle") { selecting = true }
                        .disabled(captures.isEmpty)
                    Button("Rename", systemImage: "pencil") { naming = .rename(project) }
                    Button("Export", systemImage: "square.and.arrow.up") { exporting = true }
                        .disabled(captures.isEmpty)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Group {
                if selecting {
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label(selection.isEmpty ? "Delete" : "Delete \(selection.count)", systemImage: "trash")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .tint(.red)
                    .disabled(selection.isEmpty)
                } else {
                    Button {
                        onCapture(project)
                    } label: {
                        Label("Measure", systemImage: "camera.fill")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .confirmationDialog(deleteTitle, isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteSelected(from: captures) }
        }
        .onChange(of: captures.isEmpty) { _, empty in if empty { endSelecting() } }
        .sheet(isPresented: $exporting) { ExportView(project: project) }
        .nameAlert(request: $naming) { _, name in
            project.name = name
            project.updatedAt = Date()
        }
    }

    private var selectionTitle: String {
        selection.isEmpty ? "Select Photos" : "\(selection.count) Selected"
    }

    private var deleteTitle: String {
        selection.count == 1 ? "Delete 1 photo and its measurements?"
                             : "Delete \(selection.count) photos and their measurements?"
    }

    private func toggle(_ capture: Capture) {
        let id = capture.persistentModelID
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func deleteSelected(from captures: [Capture]) {
        let now = Date()
        for c in captures where selection.contains(c.persistentModelID) { Store.softDelete(c, now: now) }
        endSelecting()
    }

    private func endSelecting() {
        selecting = false
        selection = []
    }
}

private struct CaptureCell: View {
    let capture: Capture
    /// nil when not selecting.
    var selected: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumbnail(data: capture.thumbnail)
                .frame(height: 180)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    TierBadge(tier: capture.tier)
                        .background(.regularMaterial, in: Capsule())
                        .padding(6)
                }
                .overlay {
                    if selected == true {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let selected {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, selected ? Color.accentColor : .black.opacity(0.3))
                            .shadow(radius: 2)
                            .padding(8)
                    }
                }
            Text(capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(.subheadline.weight(.medium))
            let n = capture.measurements?.count ?? 0
            Text("\(n) \(n == 1 ? "measurement" : "measurements")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
