import SwiftUI
import UIKit

/// Keeps images loaded during this app session, so scrolling back to a shop or
/// reopening its page doesn't fetch (and, for Google photos, pay for) the same photo
/// again. On top of that, the standard HTTP cache honors each server's own cache
/// headers. Photos are not saved beyond that: Google's terms don't allow storing
/// Places photos long-term.
@MainActor
final class ImageMemoryCache {
    static let shared = ImageMemoryCache()

    private let images = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config)
    }()

    private init() {
        images.totalCostLimit = 120 * 1024 * 1024   // ~120 MB of decoded pixels
    }

    func cached(_ url: URL) -> UIImage? { images.object(forKey: url as NSURL) }

    /// One download per URL, however many views ask for it at once.
    func image(for url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        if let running = inFlight[url] { return await running.value }
        let task = Task<UIImage?, Never> { [session] in
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = try? await session.data(from: url).0
            }
            guard let data, let image = UIImage(data: data) else { return nil }
            return await image.byPreparingForDisplay() ?? image
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image {
            let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
            images.setObject(image, forKey: url as NSURL, cost: cost)
        }
        return image
    }
}

/// Drop-in for AsyncImage, backed by ImageMemoryCache. A cached image shows on the
/// first frame, with no placeholder flash.
struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    var transaction = Transaction()
    @ViewBuilder let content: (AsyncImagePhase) -> Content

    @State private var phase: AsyncImagePhase

    init(url: URL?, transaction: Transaction = Transaction(),
         @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.transaction = transaction
        self.content = content
        if let url, let hit = ImageMemoryCache.shared.cached(url) {
            _phase = State(initialValue: .success(Image(uiImage: hit)))
        } else {
            _phase = State(initialValue: .empty)
        }
    }

    var body: some View {
        content(phase)
            .task(id: url) {
                guard let url else { phase = .failure(URLError(.badURL)); return }
                if let hit = ImageMemoryCache.shared.cached(url) {
                    phase = .success(Image(uiImage: hit))
                    return
                }
                phase = .empty
                let image = await ImageMemoryCache.shared.image(for: url)
                guard !Task.isCancelled else { return }
                withTransaction(transaction) {
                    phase = image.map { .success(Image(uiImage: $0)) } ?? .failure(URLError(.cannotDecodeContentData))
                }
            }
    }
}
