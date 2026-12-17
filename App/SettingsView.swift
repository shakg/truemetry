import CaptureKit
import CloudKit
import ExportKit
import MeasureCore
import PhotosUI
import SwiftData
import SwiftUI
import Storage

/// Units, report branding, iCloud status and Pro (PRD "Settings").
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw
    @AppStorage(ReportSettings.companyKey) private var company = ""
    @AppStorage(ReportSettings.paperKey) private var paperRaw = PaperSize.default(for: .current).rawValue
    @AppStorage(SyncSettings.enabledKey) private var syncOn = true
    @State private var logoItem: PhotosPickerItem?
    @State private var logo: UIImage?
    @State private var account = "Checking…"
    @State private var bytes = 0
    private let store = Purchases.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Length", selection: $unitRaw) {
                        ForEach(LengthUnit.allCases, id: \.rawValue) { u in
                            Text(u.title).tag(u.rawValue)
                        }
                    }
                }
                Section {
                    TextField("Company name", text: $company)
                    PhotosPicker(selection: $logoItem, matching: .images) {
                        HStack {
                            Text(logo == nil ? "Add logo" : "Change logo")
                            Spacer()
                            if let logo {
                                Image(uiImage: logo).resizable().scaledToFit().frame(height: 32)
                            }
                        }
                    }
                    if logo != nil {
                        Button("Remove logo", role: .destructive) {
                            try? FileManager.default.removeItem(at: ReportSettings.logoURL)
                            logo = nil
                        }
                    }
                    Picker("Paper", selection: $paperRaw) {
                        Text("A4").tag(PaperSize.a4.rawValue)
                        Text("US Letter").tag(PaperSize.letter.rawValue)
                    }
                } header: {
                    Text("PDF report")
                } footer: {
                    Text("Shown on the report cover.")
                }
                Section {
                    Toggle("iCloud sync", isOn: $syncOn)
                    LabeledContent("Status", value: syncOn ? account : "Off")
                    LabeledContent("Storage used", value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Projects sync through your private iCloud. Changing sync takes effect the next time Truemetry opens.")
                }
                Section("Truemetry Pro") {
                    if store.isPro {
                        Label("Pro unlocked", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        let used = (try? Store.countedCaptures(in: context)) ?? 0
                        LabeledContent("Free captures used", value: "\(min(used, Store.freeCaptureLimit)) of \(Store.freeCaptureLimit)")
                        Button("Restore purchase") { Task { await store.restore() } }
                    }
                }
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    LabeledContent("Measuring mode", value: modeText)
                    LabeledContent("MeasureCore", value: MeasureCore.version)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task {
                logo = ReportSettings.logo().flatMap(UIImage.init(data:))
                bytes = (try? Store.bytesUsed(in: context)) ?? 0
                account = await Self.accountText()
            }
            .onChange(of: logoItem) {
                Task { await saveLogo() }
            }
        }
    }

    private func saveLogo() async {
        guard let data = try? await logoItem?.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        // Keep logos small: 600 px on the long side, PNG for transparency.
        let s = min(1, 600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * s, height: image.size.height * s)
        let small = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let png = small.pngData() else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? png.write(to: ReportSettings.logoURL)
        logo = small
    }

    private static func accountText() async -> String {
        #if targetEnvironment(simulator)
        return "Not available in the Simulator"
        #else
        do {
            switch try await CKContainer(identifier: Store.cloudContainerID).accountStatus() {
            case .available: return "On"
            case .noAccount: return "Sign in to iCloud in Settings"
            case .restricted: return "Restricted on this device"
            case .temporarilyUnavailable: return "Temporarily unavailable"
            case .couldNotDetermine: return "Unknown"
            @unknown default: return "Unknown"
            }
        } catch {
            return "Unavailable"
        }
        #endif
    }

    private var modeText: String {
        switch TierDetector.current() {
        case .precision: "Precision (LiDAR)"
        case .surface: "Surface"
        case .unsupported: "AR not available"
        }
    }
}
