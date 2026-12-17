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

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let captures = project.sortedCaptures
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(captures) { capture in
                    NavigationLink(value: capture) {
                        CaptureCell(capture: capture)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { Store.softDelete(capture) }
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
        .navigationTitle(project.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Rename", systemImage: "pencil") { naming = .rename(project) }
                Button("Export", systemImage: "square.and.arrow.up") { exporting = true }
                    .disabled(project.sortedCaptures.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                onCapture(project)
            } label: {
                Label("Measure", systemImage: "camera.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: $exporting) { ExportView(project: project) }
        .nameAlert(request: $naming) { _, name in
            project.name = name
            project.updatedAt = Date()
        }
    }
}

private struct CaptureCell: View {
    let capture: Capture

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
