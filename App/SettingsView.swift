import CaptureKit
import MeasureCore
import SwiftUI

/// Units and app info. Report branding and iCloud status arrive in M2.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw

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
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    LabeledContent("Measuring mode", value: modeText)
                    LabeledContent("MeasureCore", value: MeasureCore.version)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private var modeText: String {
        switch TierDetector.current() {
        case .precision: "Precision (LiDAR)"
        case .surface: "Surface"
        case .unsupported: "AR not available"
        }
    }
}
