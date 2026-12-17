import ExportKit
import MeasureCore
import PDFKit
import SwiftData
import SwiftUI
import Storage

/// Converts stored models to export input.
@MainActor
enum ReportBuilder {
    static func project(_ project: Project, only capture: Capture? = nil) -> ReportProject {
        let captures: [Capture] = capture.map { [$0] } ?? Array(project.sortedCaptures.reversed())
        return ReportProject(name: project.name, captures: captures.enumerated().compactMap { i, c in
            self.capture(c, title: "Capture \(i + 1) · \(c.createdAt.formatted(date: .abbreviated, time: .shortened))")
        })
    }

    static func capture(_ c: Capture, title: String) -> ReportCapture? {
        guard let bundle = try? c.bundle() else { return nil }
        let items = c.sortedMeasurements.map { m in
            ReportItem(label: m.label, kind: m.kind, shown: m.shown, measured: m.measured, points: m.points,
                       colorIndex: m.colorIndex, lineWidthIndex: m.lineWidthIndex)
        }
        let notes = (c.notes ?? []).map { ReportNote(text: $0.text, point: $0.point) }
        return ReportCapture(title: title, meta: bundle.meta, photo: bundle.photo, items: items, notes: notes)
    }
}

/// Report branding and paper (Settings).
enum ReportSettings {
    static let companyKey = "reportCompany"
    static let paperKey = "reportPaper"
    static let logoFile = "report-logo.png"

    static var logoURL: URL {
        URL.applicationSupportDirectory.appending(path: logoFile)
    }

    static func logo() -> Data? { try? Data(contentsOf: logoURL) }

    static func options(unit: LengthUnit) -> ReportOptions {
        let d = UserDefaults.standard
        let paper = d.string(forKey: paperKey).flatMap(PaperSize.init(rawValue:)) ?? .default(for: .current)
        return ReportOptions(unit: unit, paper: paper, companyName: d.string(forKey: companyKey) ?? "", logo: logo())
    }
}

/// Flow 4: pick a format, preview, share (EXP-1 to EXP-4).
struct ExportView: View {
    let project: Project
    /// Export only this capture; nil exports the whole project.
    var capture: Capture?

    enum Format: String, CaseIterable, Identifiable {
        case pdf = "PDF report"
        case images = "Images"
        case csv = "CSV"
        case accuracy = "Accuracy log"
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw
    @State private var format: Format = .pdf
    @State private var includeTable = true
    @State private var png = false
    @State private var files: [URL] = []
    @State private var pdf: PDFDocument?
    @State private var info: [String] = []
    @State private var working = false

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .centimetres }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Format", selection: $format) {
                    ForEach(Format.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if format == .images {
                    Form {
                        Toggle("Measurement table", isOn: $includeTable)
                        Picker("File type", selection: $png) {
                            Text("JPEG").tag(false)
                            Text("PNG").tag(true)
                        }
                    }
                    .frame(maxHeight: 140)
                }

                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !files.isEmpty {
                    ShareLink(items: files) {
                        Label(files.count == 1 ? "Share" : "Share \(files.count) files", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                    .padding(.bottom)
                }
            }
            .navigationTitle(capture == nil ? "Export project" : "Export capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task(id: "\(format.rawValue)-\(includeTable)-\(png)-\(unitRaw)") { await build() }
        }
    }

    @ViewBuilder private var preview: some View {
        if working {
            ProgressView("Preparing…")
        } else if format == .pdf, let pdf {
            PDFPreview(document: pdf)
        } else if !info.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(info, id: \.self) { Text($0).font(.callout.monospaced()) }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView("Nothing to export", systemImage: "tray")
        }
    }

    private func build() async {
        working = true
        defer { working = false }
        let report = ReportBuilder.project(project, only: capture)
        let dir = URL.temporaryDirectory.appending(path: "export-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = safeName(project.name)
        files = []
        pdf = nil
        info = []
        await Task.yield()
        switch format {
        case .pdf:
            let data = PDFReport.render(report, options: ReportSettings.options(unit: unit))
            let url = dir.appending(path: "\(base).pdf")
            if (try? data.write(to: url)) != nil {
                files = [url]
                pdf = PDFDocument(data: data)
            }
        case .images:
            for (i, c) in report.captures.enumerated() {
                guard let image = AnnotatedImage.render(c, unit: unit, includeTable: includeTable),
                      let data = png ? image.pngData() : image.jpegData(compressionQuality: 0.9) else { continue }
                let url = dir.appending(path: "\(base)-\(i + 1).\(png ? "png" : "jpg")")
                if (try? data.write(to: url)) != nil { files.append(url) }
            }
            info = files.isEmpty ? ["No photos to export yet."] : files.map(\.lastPathComponent)
        case .csv:
            let text = CSVExport.make(report, unit: unit)
            let url = dir.appending(path: "\(base).csv")
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil { files = [url] }
            info = text.split(separator: "\r\n").prefix(40).map(String.init)
        case .accuracy:
            let text = AccuracyCSV.make(report)
            let url = dir.appending(path: "\(base)-accuracy.csv")
            let summary = AccuracyCSV.summary(report)
            if !summary.isEmpty, (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil { files = [url] }
            info = summary.isEmpty
                ? ["No tape values yet. Open a distance, type the steel-tape value under Tape value, then export here."]
                : summary + [""] + text.split(separator: "\r\n").prefix(40).map(String.init)
        }
    }

    private func safeName(_ s: String) -> String {
        let cleaned = s.components(separatedBy: CharacterSet.alphanumerics.union(.init(charactersIn: " -_")).inverted).joined()
        return cleaned.isEmpty ? "Truemetry" : cleaned
    }
}

private struct PDFPreview: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .secondarySystemBackground
        return v
    }

    func updateUIView(_ v: PDFView, context: Context) {
        if v.document !== document { v.document = document }
    }
}
