import Foundation

/// The photographer behind a Google Places photo. Google requires crediting the
/// author whenever a photo is shown; thumbnails may skip it as long as the larger
/// version shows it, so the full-screen viewer displays this.
nonisolated struct PhotoCredit: Sendable, Equatable {
    let name: String
    let profileURL: URL?
}

/// Remembers each Google photo URL's author, filled in as the URLs are built from
/// API responses. Keyed by URL so the CoffeeShop model and saved favorites don't
/// need to change: opening a shop re-fetches its details, which refills this.
nonisolated final class PhotoCredits: @unchecked Sendable {
    static let shared = PhotoCredits()
    private var byURL: [String: [PhotoCredit]] = [:]
    private let lock = NSLock()

    func set(_ credits: [PhotoCredit], for url: String) {
        guard !credits.isEmpty else { return }
        lock.lock(); byURL[url] = credits; lock.unlock()
    }

    func credits(for url: String) -> [PhotoCredit] {
        lock.lock(); defer { lock.unlock() }
        return byURL[url] ?? []
    }

    /// Google sends authors as HTML links: <a href="https://maps.google.com/maps/contrib/123">Jane Doe</a>
    static func parse(_ htmlAttributions: [String]) -> [PhotoCredit] {
        htmlAttributions.compactMap { html in
            let href = html.firstMatch(of: /href\s*=\s*"([^"]*)"/).map { String($0.1) }
            let text = html
                .replacing(/<[^>]+>/, with: "")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return PhotoCredit(name: text, profileURL: href.flatMap(URL.init(string:)))
        }
    }
}
