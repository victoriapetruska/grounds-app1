import Foundation
import Combine

/// Real, durable favorites — persisted to disk so they survive app restarts and are
/// visible from Profile independent of whatever MapViewModel happens to have loaded
/// in its current session. CoffeeShop is already Codable, so we just store full
/// snapshots (enough to render a row without re-fetching from Yelp/Apple Maps).
/// A named group of saved spots (a Grounds Pro perk), e.g. "Work-friendly".
struct SpotList: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var shopIDs: [String]
}

@MainActor
class FavoritesStore: ObservableObject {
    @Published private(set) var favorites: [CoffeeShop] = []
    @Published private(set) var lists: [SpotList] = []

    private static let key = "grounds.favoriteShops"
    static let listsKey = "grounds.spotLists"
    /// When each spot was saved, for the "still thinking about it?" nudge.
    static let savedDatesKey = "grounds.savedDates"
    private var savedDates: [String: Date] =
        (UserDefaults.standard.dictionary(forKey: savedDatesKey) as? [String: Date]) ?? [:]

    func savedDate(_ shopID: String) -> Date? { savedDates[shopID] }

    private func setSavedDate(_ shopID: String, _ date: Date?) {
        savedDates[shopID] = date
        UserDefaults.standard.set(savedDates, forKey: Self.savedDatesKey)
    }

    init() { load() }

    // MARK: - Lists (Pro)

    @discardableResult
    func createList(named name: String) -> SpotList? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let list = SpotList(id: UUID(), name: String(trimmed.prefix(40)), shopIDs: [])
        lists.append(list)
        saveLists()
        return list
    }

    func rename(_ listID: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = lists.firstIndex(where: { $0.id == listID }) else { return }
        lists[i].name = String(trimmed.prefix(40))
        saveLists()
    }

    func deleteList(_ listID: UUID) {
        lists.removeAll { $0.id == listID }
        saveLists()
    }

    func isInList(_ shopID: String, _ listID: UUID) -> Bool {
        lists.first { $0.id == listID }?.shopIDs.contains(shopID) ?? false
    }

    /// Adding a shop to a list also saves it, so every listed shop shows in Saved spots.
    func toggle(_ shop: CoffeeShop, inList listID: UUID) {
        guard let i = lists.firstIndex(where: { $0.id == listID }) else { return }
        if let j = lists[i].shopIDs.firstIndex(of: shop.id) {
            lists[i].shopIDs.remove(at: j)
        } else {
            if !isFavorited(shop.id) { toggle(shop) }
            lists[i].shopIDs.insert(shop.id, at: 0)
        }
        saveLists()
    }

    func shops(in listID: UUID) -> [CoffeeShop] {
        guard let ids = lists.first(where: { $0.id == listID })?.shopIDs else { return [] }
        return ids.compactMap { id in favorites.first { $0.id == id } }
    }

    func isFavorited(_ shopID: String) -> Bool {
        favorites.contains { $0.id == shopID }
    }

    func toggle(_ shop: CoffeeShop) {
        if let idx = favorites.firstIndex(where: { $0.id == shop.id }) {
            favorites.remove(at: idx)
            removeFromAllLists(shop.id)
            setSavedDate(shop.id, nil)
        } else {
            var saved = shop
            saved.isFavorited = true
            favorites.insert(saved, at: 0)   // most recently saved first
            setSavedDate(shop.id, Date())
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
        removeFromAllLists(shopID)
        setSavedDate(shopID, nil)
        save()
    }

    /// Account deletion: forget every saved spot and list.
    func removeAll() {
        favorites = []
        lists = []
        savedDates = [:]
        UserDefaults.standard.removeObject(forKey: Self.savedDatesKey)
        UserDefaults.standard.removeObject(forKey: Self.key)
        UserDefaults.standard.removeObject(forKey: Self.listsKey)
    }

    private func removeFromAllLists(_ shopID: String) {
        guard lists.contains(where: { $0.shopIDs.contains(shopID) }) else { return }
        for i in lists.indices { lists[i].shopIDs.removeAll { $0 == shopID } }
        saveLists()
    }

    private func saveLists() {
        guard let data = try? JSONEncoder().encode(lists) else { return }
        UserDefaults.standard.set(data, forKey: Self.listsKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([CoffeeShop].self, from: data)
        else { return }
        favorites = decoded
        if let listData = UserDefaults.standard.data(forKey: Self.listsKey),
           let decodedLists = try? JSONDecoder().decode([SpotList].self, from: listData) {
            lists = decodedLists
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
