import Foundation
import Observation
import StoreKit

/// Optional tips that support development only.
///
/// **No feature unlocks.** Purchases never change encoding, profiles, limits,
/// or any other app capability. Tips are consumable IAPs (can tip more than once).
@MainActor
@Observable
final class TipStore {

    /// Product IDs — create matching **Consumable** IAPs in App Store Connect.
    static let productIDs: [String] = [
        "com.adamnewbold.minamise.tip.small",
        "com.adamnewbold.minamise.tip.medium",
        "com.adamnewbold.minamise.tip.large",
    ]

    private(set) var products: [Product] = []
    private(set) var isLoading = false
    var statusMessage: String?
    var errorMessage: String?

    @ObservationIgnored
    nonisolated(unsafe) private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { await listenForTransactions() }
    }

    deinit {
        updatesTask?.cancel()
    }

    /// Load tip products from the store (or StoreKit Configuration in Debug).
    func loadProducts() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let storeProducts = try await Product.products(for: Self.productIDs)
            // Keep a stable order matching productIDs.
            products = Self.productIDs.compactMap { id in
                storeProducts.first { $0.id == id }
            }
            if products.isEmpty {
                errorMessage = String(localized: "Tips aren’t available right now. Try again later.")
            }
        } catch {
            errorMessage = String(localized: "Couldn’t load tips") + ": \(error.localizedDescription)"
            products = []
        }
    }

    /// Purchase a tip. Completing a tip does **not** unlock any features.
    func purchase(_ product: Product) async {
        errorMessage = nil
        statusMessage = nil
        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                // Consumable tip — finish so it can be bought again.
                await transaction.finish()
                statusMessage = String(localized: "Thank you for supporting Minamise.")
            case .userCancelled:
                break
            case .pending:
                statusMessage = String(localized: "Purchase is pending approval.")
            @unknown default:
                break
            }
        } catch {
            errorMessage = String(localized: "Purchase failed") + ": \(error.localizedDescription)"
        }
    }

    // MARK: - Private

    private func listenForTransactions() async {
        for await update in Transaction.updates {
            do {
                let transaction = try checkVerified(update)
                await transaction.finish()
            } catch {
                // Unverified transaction — ignore.
            }
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw TipStoreError.unverified
        case .verified(let safe):
            return safe
        }
    }
}

enum TipStoreError: Error {
    case unverified
}
