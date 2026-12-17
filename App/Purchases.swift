import Observation
import StoreKit
import SwiftUI

/// Pro unlock: one non-consumable, Family Sharing on (PAY-1, PAY-2).
@MainActor
@Observable
final class Purchases {
    static let proID = "app.truemetry.pro"
    static let shared = Purchases()

    private(set) var isPro = false
    private(set) var product: Product?
    private(set) var busy = false
    var errorText: String?

    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func start() async {
        await refresh()
        if product == nil { product = try? await Product.products(for: [Self.proID]).first }
    }

    func refresh() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.proID, t.revocationDate == nil { pro = true }
        }
        isPro = pro
    }

    func buy() async {
        guard let product else {
            errorText = "The App Store isn't reachable right now. Try again later."
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let v):
                if case .verified(let t) = v { await t.finish() }
                await refresh()
            case .pending:
                errorText = "The purchase is waiting for approval."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    func restore() async {
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !isPro { errorText = "No Pro purchase found for this Apple Account." }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Flow 5: shown on the shutter tap after the free captures (PAY-1, PAY-3).
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    private let store = Purchases.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 8)
                ZStack {
                    Circle().fill(.tint.opacity(0.12)).frame(width: 120, height: 120)
                    Image(systemName: "ruler.fill").font(.system(size: 48)).foregroundStyle(.tint)
                }
                .accessibilityHidden(true)
                Text("Truemetry Pro").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 14) {
                    bullet("infinity", "Unlimited captures")
                    bullet("checkmark.seal", "Every tool, export and iCloud sync, as now")
                    bullet("person.2", "One purchase for your family, on every device")
                    bullet("lock.open", "Your existing captures stay free to view, edit and export")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                Spacer()
                Button {
                    Task {
                        await store.buy()
                        if store.isPro { dismiss() }
                    }
                } label: {
                    Group {
                        if store.busy { ProgressView() } else { Text(priceText).font(.headline) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.busy)
                Button("Restore purchase") {
                    Task {
                        await store.restore()
                        if store.isPro { dismiss() }
                    }
                }
                .disabled(store.busy)
                Text("One-time purchase. No subscription.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .toolbar { Button("Not now") { dismiss() } }
            .task { await store.start() }
            .alert("Purchase", isPresented: Binding(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorText ?? "")
            }
        }
    }

    private var priceText: String {
        store.product.map { "Unlock Pro for \($0.displayPrice)" } ?? "Unlock Pro"
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 28)
        }
        .font(.body)
    }
}
