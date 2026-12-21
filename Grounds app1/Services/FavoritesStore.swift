import Foundation
import Combine

/// Real, durable favorites — persisted to disk so they survive app restarts and are
/// visible from Profile independent of whatever MapViewModel happens to have loaded
/// in its current session. CoffeeShop is already Codable, so we just store full
/// snapshots (enough to render a row without re-fetching from Yelp/Apple Maps).
@MainActor
class FavoritesStore: ObservableObject {
    @Published private(set) var favorites: [CoffeeShop] = []

    private static let key = "grounds.favoriteShops"

    init() { load() }

    func isFavorited(_ shopID: String) -> Bool {
        favorites.contains { $0.id == shopID }
    }

    func toggle(_ shop: CoffeeShop) {
        if let idx = favorites.firstIndex(where: { $0.id == shop.id }) {
            favorites.remove(at: idx)
        } else {
            var saved = shop
            saved.isFavorited = true
            favorites.insert(saved, at: 0)   // most recently saved first
        }
        save()
    }

    /// Refreshes a saved shop's stored snapshot (e.g. after detail enrichment adds
    /// hours, phone or photos) so Profile shows current info. No-op if not saved.
    func updateIfSaved(_ shop: CoffeeShop) {
        guard let idx = favorites.firstIndex(where: { $0.id == shop.id }) else { return }
        var saved = shop
        saved.isFavorited = true
        guard favorites[idx] != saved else { return }
        favorites[idx] = saved
        save()
    }

    func remove(_ shopID: String) {
        favorites.removeAll { $0.id == shopID }
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([CoffeeShop].self, from: data)
        else { return }
        favorites = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
