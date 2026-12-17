import MeasureCore
import SwiftData
import SwiftUI
import Storage

/// Edit one measurement: label, colour, thickness, manual override (ANN-1, MEA-6).
struct MeasurementDetailView: View {
    @Bindable var measurement: SavedMeasurement
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = UnitPreference.defaultRaw
    @State private var manualText = ""
    @State private var manualError: String?

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .centimetres }
    private var isLength: Bool { [.distance, .polyline, .height].contains(measurement.kind) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Label", text: $measurement.label)
                    HStack(spacing: 10) {
                        ForEach(Palette.colors.indices, id: \.self) { i in
                            Button {
                                measurement.colorIndex = i
                            } label: {
                                Circle()
                                    .fill(Palette.colors[i])
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if measurement.colorIndex == i {
                                            Circle().stroke(.primary, lineWidth: 2).padding(-4)
                                        }
                                    }
                                    .frame(width: 36, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colour \(i + 1)")
                            .accessibilityAddTraits(measurement.colorIndex == i ? .isSelected : [])
                        }
                    }
                    Picker("Line", selection: $measurement.lineWidthIndex) {
                        Text("Thin").tag(0)
                        Text("Medium").tag(1)
                        Text("Thick").tag(2)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Measured") {
                    LabeledContent(measurement.kind.title) {
                        Text(UnitFormatter.result(measurement.measured, unit: unit)).monospacedDigit()
                    }
                    LabeledContent("Source") { SourceBadge(source: measurement.source) }
                    if measurement.farWarning {
                        Label("Some points are more than 3 m away, so the ± is wider.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }

                if isLength {
                    Section {
                        TextField(placeholder, text: $manualText)
                            .keyboardType(.numbersAndPunctuation)
                            .onSubmit(applyManual)
                        if let manualError {
                            Text(manualError).font(.footnote).foregroundStyle(.red)
                        }
                        if measurement.manualValue != nil {
                            Button("Use measured value", role: .destructive) {
                                measurement.manualValue = nil
                                manualText = ""
                                touch()
                            }
                        }
                    } header: {
                        Text("Tape value")
                    } footer: {
                        Text("A typed value is shown as Manual and kept in exports.")
                    }
                }

                Section {
                    Button("Delete measurement", role: .destructive) {
                        context.delete(measurement)
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .navigationTitle(measurement.label.isEmpty ? measurement.kind.title : measurement.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") {
                    if !manualText.isEmpty { applyManual() }
                    touch()
                    if manualError == nil { dismiss() }
                }
            }
            .onAppear {
                manualText = measurement.manualValue.map { UnitFormatter.length($0, unit: unit) } ?? ""
            }
        }
    }

    private var placeholder: String {
        unit == .feetInches ? "e.g. 5' 3 1/2\"" : "Value in \(unit.rawValue)"
    }

    private func applyManual() {
        guard let v = UnitParser.length(manualText, unit: unit) else {
            manualError = "Type a length like \(UnitFormatter.length(0.825, unit: unit))."
            return
        }
        manualError = nil
        measurement.manualValue = v
        touch()
    }

    private func touch() {
        measurement.updatedAt = Date()
        try? context.save()
    }
}
