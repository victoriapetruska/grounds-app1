import Foundation
import MapKit
import CoreLocation
import Combine
import SwiftUI

@MainActor
class MapViewModel: ObservableObject {

    // ── Published state ───────────────────────────────────────────────────────
    @Published var shops: [CoffeeShop]      = []
    @Published var selectedShop: CoffeeShop?
    @Published var searchText: String        = ""
    @Published var isSearching: Bool         = false
    @Published var hasCenteredOnUser: Bool   = false
    @Published var dataSource: DataSource    = .loading

    // Default: continental US center — snaps to GPS on first location fix
    @Published var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
        span:   MKCoordinateSpan(latitudeDelta: 60.0, longitudeDelta: 60.0)
    )
    @Published var filterTag: String?        = nil
    @Published var showOnlyOpen: Bool        = false
    @Published var currentShopReviews: [Review] = []

    /// Bumped whenever mapRegion is changed programmatically (not by user panning), so the
    /// view can resync its MapCameraPosition — MKCoordinateRegion isn't Equatable, so a plain
    /// onChange(of: mapRegion) isn't possible.
    @Published var cameraRevision: Int = 0

    /// The map area the person last searched with "Search this area". While set, the
    /// list shows that area's shops instead of the ones around them. nil = near me.
    @Published var searchedArea: MKCoordinateRegion?

    enum DataSource { case loading, google, failed }

    /// Filter chips: only tags that real shops currently loaded actually have, so a
    /// chip never leads to an empty map.
    var allTags: [String] {
        Array(Set(shops.flatMap(\.tags))).sorted()
    }

    // ── Region dedup: track which grid cells have already been fetched ────────
    private var fetchedCells: Set<String>    = []

    // ── Filtered shops for map + list ─────────────────────────────────────────
    var filteredShops: [CoffeeShop] {
        var result = shops
        if showOnlyOpen { result = result.filter { $0.isOpenNow } }
        if let tag = filterTag { result = result.filter { $0.tags.contains(tag) } }
        if !searchText.isEmpty {
            result = result.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.address.localizedCaseInsensitiveContains(searchText)
            }
        }
        return result
    }

    // ── Location handling ─────────────────────────────────────────────────────
    func centerOnUser(_ location: CLLocation) {
        searchedArea = nil
        let coord = location.coordinate
        withAnimation(.easeInOut(duration: 0.8)) {
            mapRegion = MKCoordinateRegion(
                center: coord,
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }
        cameraRevision += 1
        Task { await fetchNearby(coordinate: coord) }
    }

    // ── Primary entry point — called on pan, location fix, and search ─────────
    func fetchNearby(coordinate: CLLocationCoordinate2D? = nil,
                     region: MKCoordinateRegion? = nil,
                     forceRefresh: Bool = false) async {

        let center = coordinate ?? region?.center ?? mapRegion.center
        let cellKey = gridKey(center)

        // Skip if this cell was already loaded (unless forced)
        if !forceRefresh && fetchedCells.contains(cellKey) { return }

        isSearching = true
        defer { isSearching = false }

        // Google Places only — real ratings, photos, hours and open status. There is
        // deliberately no fallback to other sources or sample data: if Google can't
        // load, the map says so (dataSource == .failed) and offers a retry.
        guard PlacesConfig.hasGoogleKey else {
            print("[Grounds] No Google Places key in Secrets.plist")
            dataSource = .failed
            return
        }
        do {
            let fetched = try await GooglePlacesService.shared.fetchNearby(
                coordinate: center,
                forceRefresh: forceRefresh
            )
            mergeShops(fetched)
            fetchedCells.insert(cellKey)
            dataSource = .google
        } catch {
            print("[Grounds] Google Places error: \(error.localizedDescription)")
            dataSource = .failed
        }
    }

    /// Retry the area currently on screen after a failed load.
    func retryFetch() {
        Task { await fetchNearby(region: mapRegion, forceRefresh: true) }
    }

    // ── Called when user taps "Search this area" after panning ───────────────
    func fetchForVisibleRegion() {
        searchedArea = mapRegion
        Task { await fetchNearby(region: mapRegion, forceRefresh: true) }
    }

    // ── Lazy-load rich details for a shop (phone, hours, reviews) ─────────────
    func enrichShop(_ shop: CoffeeShop) async {
        guard let placeID = shop.placeID, PlacesConfig.hasGoogleKey else { return }
        guard let idx = shops.firstIndex(where: { $0.id == shop.id }) else { return }

        do {
            guard let details = try await GooglePlacesService.shared.fetchDetails(placeID: placeID)
            else { return }

            let existing = shops[idx]
            let updated = CoffeeShop(
                id: existing.id, name: existing.name, address: existing.address,
                latitude: existing.latitude, longitude: existing.longitude,
                rating: existing.rating, reviewCount: existing.reviewCount,
                priceLevel: existing.priceLevel, tags: existing.tags,
                hours: details.hours.isEmpty ? existing.hours : details.hours,
                photos: details.photos.isEmpty ? existing.photos : details.photos,
                isVerified: existing.isVerified,
                checkInCount: existing.checkInCount, isFavorited: existing.isFavorited,
                placeID: existing.placeID, openNow: existing.openNow,
                phoneNumber: details.phone,
                website: existing.website
            )

            shops[idx] = updated
            // Also update selectedShop if it's this one
            if selectedShop?.id == shop.id {
                selectedShop = updated
                currentShopReviews = details.reviews
            }
        } catch {
            print("[Grounds] Detail fetch error: \(error.localizedDescription)")
        }
    }

    // ── UI helpers ─────────────────────────────────────────────────────────────
    func selectShop(_ shop: CoffeeShop) {
        selectedShop = shop
        currentShopReviews = []
        Task { await enrichShop(shop) }
    }

    func clearSelection() { selectedShop = nil }

    func checkIn(to shop: CoffeeShop) {
        if let idx = shops.firstIndex(where: { $0.id == shop.id }) {
            shops[idx].checkInCount += 1
        }
    }

    // ── Private helpers ────────────────────────────────────────────────────────

    private func isChain(_ name: String) -> Bool { ShopFilter.isChain(name) }

    /// Merge new shops into the list — deduplicate by id, prefer newer entries, drop chains.
    /// Also drops any leftover mock/seed shops the moment real results arrive, so a real
    /// fetch always fully replaces the placeholder data instead of mixing with it forever.
    private func mergeShops(_ newShops: [CoffeeShop]) {
        let independentShops = newShops.filter { !isChain($0.name) }
        let realShops = shops.filter { !$0.isMock }
        var dict: [String: CoffeeShop] = Dictionary(uniqueKeysWithValues: realShops.map { ($0.id, $0) })
        for shop in independentShops {
            // Preserve user state (favorites, checkIns) if shop already exists
            if let existing = dict[shop.id] {
                var updated = shop
                updated.isFavorited  = existing.isFavorited
                updated.checkInCount = max(existing.checkInCount, shop.checkInCount)
                dict[shop.id] = updated
            } else {
                dict[shop.id] = shop
            }
        }
        shops = Array(dict.values).sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
    }

    private func gridKey(_ coord: CLLocationCoordinate2D) -> String {
        let g = PlacesConfig.gridCellDegrees
        return "\(Int(coord.latitude / g))_\(Int(coord.longitude / g))"
    }
}

extension Double {
    func rounded(to places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
