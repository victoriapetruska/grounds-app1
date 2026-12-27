import Foundation
import Combine

/// Grounds for Shops (joingrounds.app/owners): offers and shop stories that
/// verified owners post. Read-only from the app, through Supabase's public API.
/// The database only ever returns LIVE offers and profiles of APPROVED shops
/// (row-level security in supabase/schema.sql), and the app sends nothing
/// about the person using it: just the Google place IDs on screen.
enum SupabaseConfig {
    static let url = URL(string: "https://ksofbxcuzukewltlzers.supabase.co")!
    /// Publishable key: public by design (it can only do what the database rules allow).
    static let publishableKey = "sb_publishable_WXr6sPMTjeqfMhHBeii2Ow_rdCSmBp4"
}

struct ShopOffer: Codable, Identifiable, Hashable {
    let id: String
    let placeID: String
    let title: String
    let details: String
    let startsAt: Date
    let endsAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, details
        case placeID = "place_id", startsAt = "starts_at", endsAt = "ends_at"
    }

    var isLive: Bool { (startsAt...endsAt).contains(Date()) }
}

struct OwnerShopProfile: Codable, Hashable {
    let placeID: String
    let description: String
    let specialties: [String]
    let website: String
    let instagram: String

    enum CodingKeys: String, CodingKey {
        case description, specialties, website, instagram
        case placeID = "place_id"
    }

    var isEmpty: Bool { description.isEmpty && specialties.isEmpty && website.isEmpty && instagram.isEmpty }
    var websiteURL: URL? { website.hasPrefix("https://") ? URL(string: website) : nil }
    var instagramURL: URL? { instagram.isEmpty ? nil : URL(string: "https://instagram.com/\(instagram)") }
}

@MainActor
final class ShopPromoService: ObservableObject {
    /// Live offers by Google place ID (only shops that have some).
    @Published private(set) var offers: [String: [ShopOffer]] = [:]

    private var checkedAt: [String: Date] = [:]
    private var profiles: [String: OwnerShopProfile?] = [:]
    private static let staleAfter: TimeInterval = 10 * 60

    func liveOffers(for placeID: String) -> [ShopOffer] {
        (offers[placeID] ?? []).filter(\.isLive)
    }

    func hasOffer(_ placeID: String) -> Bool { !liveOffers(for: placeID).isEmpty }

    /// Fetches offers for shops not checked in the last 10 minutes.
    func refresh(placeIDs: [String], force: Bool = false) async {
        let now = Date()
        let due = Array(Set(placeIDs)).filter { id in
            Self.isPlaceID(id) && (force || checkedAt[id].map { now.timeIntervalSince($0) > Self.staleAfter } ?? true)
        }
        guard !due.isEmpty else { return }
        for id in due { checkedAt[id] = now }   // don't double-fetch while in flight

        // Its own task, so the map refreshing its shop list (which restarts the
        // calling view task) can't cancel a request that's already on its way.
        await Task { await self.fetch(due) }.value
    }

    private func fetch(_ due: [String]) async {
        for chunk in stride(from: 0, to: due.count, by: 40).map({ Array(due[$0..<min($0 + 40, due.count)]) }) {
            do {
                let found: [ShopOffer] = try await Self.get("promotions", select: "id,place_id,title,details,starts_at,ends_at",
                                                            placeIDs: chunk, order: "ends_at.asc")
                let grouped = Dictionary(grouping: found, by: \.placeID)
                for id in chunk { offers[id] = grouped[id] }
            } catch {
                for id in chunk { checkedAt[id] = nil }   // try again next time
                print("[Grounds] Offers fetch failed: \(error.localizedDescription)")
            }
        }
    }

    /// The owner's description, specialties and links, if the shop has an approved owner.
    func profile(for placeID: String) async -> OwnerShopProfile? {
        if let cached = profiles[placeID] { return cached }
        guard Self.isPlaceID(placeID) else { return nil }
        do {
            let rows: [OwnerShopProfile] = try await Self.get("shop_profiles", select: "place_id,description,specialties,website,instagram",
                                                              placeIDs: [placeID], order: nil)
            let profile = rows.first.flatMap { $0.isEmpty ? nil : $0 }
            profiles[placeID] = .some(profile)
            return profile
        } catch {
            return nil   // not cached, so it's retried next time
        }
    }

    // MARK: Networking

    /// Google place IDs are letters, digits, "-" and "_". Anything else (e.g. an
    /// Apple Maps fallback shop) can't have an owner profile, so it's skipped.
    nonisolated static func isPlaceID(_ id: String) -> Bool {
        id.count >= 5 && id.count <= 300
            && id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    }

    private static func get<T: Decodable>(_ table: String, select: String, placeIDs: [String], order: String?) async throws -> [T] {
        var components = URLComponents(url: SupabaseConfig.url.appendingPathComponent("rest/v1/\(table)"),
                                       resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "select", value: select),
            URLQueryItem(name: "place_id", value: "in.(\(placeIDs.map { "\"\($0)\"" }.joined(separator: ",")))"),
        ]
        if let order { items.append(URLQueryItem(name: "order", value: order)) }
        components.queryItems = items
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try decoder.decode([T].self, from: data)
    }

    /// Postgres sends times like 2026-12-26T18:02:37.123456+00:00.
    nonisolated static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseTimestamp(raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
            }
            return date
        }
        return d
    }()

    nonisolated static func parseTimestamp(_ raw: String) -> Date? {
        // Drop fractional seconds (any number of digits), then parse plain ISO 8601.
        let trimmed = raw.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: trimmed)
    }
}
