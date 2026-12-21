import Foundation
import Combine
import StoreKit

/// One-time "buy the developer a coffee" tips. Consumable purchases that unlock
/// nothing; they only say thanks.
@MainActor
final class TipJar: ObservableObject {
    static let productIDs = ["grounds_tip_small", "grounds_tip_medium", "grounds_tip_large"]
    static let countKey = "grounds.tipsGiven"

    @Published private(set) var tips: [Product] = []
    @Published private(set) var isLoading = true
    @Published private(set) var purchasingID: String?
    @Published private(set) var thanked = false
    @Published var errorMessage: String?
    @Published private(set) var tipsGiven = UserDefaults.standard.integer(forKey: TipJar.countKey)

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            tips = try await Product.products(for: Self.productIDs).sorted { $0.price < $1.price }
            errorMessage = tips.isEmpty ? "The tip jar isn't available right now. Check back soon." : nil
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "load the tip jar")
        }
    }

    func buy(_ product: Product) async {
        purchasingID = product.id
        defer { purchasingID = nil }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                tipsGiven += 1
                UserDefaults.standard.set(tipsGiven, forKey: Self.countKey)
                errorMessage = nil
                thanked = true
            case .success(.unverified):
                errorMessage = "Couldn't confirm that tip with the App Store. Check your purchase history before trying again."
            case .userCancelled, .pending:
                break
            @unknown default:
                break
            }
        } catch {
            if !FriendlyError.isCancellation(error) {
                errorMessage = FriendlyError.message(error, couldnt: "send the tip")
            }
        }
    }
}
