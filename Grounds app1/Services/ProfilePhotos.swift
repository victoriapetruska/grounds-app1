import SwiftUI
import UIKit
import CloudKit
import Combine

/// Everyone's profile photos. Yours is uploaded to your public profile record
/// (field `photo`) so it shows on the leaderboard, friends lists, battles and
/// reviews; other people's are downloaded from theirs and cached on the phone.
@MainActor
final class ProfilePhotos: ObservableObject {
    static let shared = ProfilePhotos()

    @Published private(set) var images: [String: UIImage] = [:]

    private let publicDB = CKContainer(identifier: "iCloud.coffeeground.Grounds-app1").publicCloudDatabase
    private var checkedAt: [String: Date] = [:]
    private var inFlight: Set<String> = []
    private var myID: String?

    /// How long before someone's photo is checked again for a change.
    private let staleness: TimeInterval = 30 * 60
    private static let pendingKey = "grounds.profilePhotoPending"   // "upload" or "remove"

    private init() {}

    // MARK: Reading

    func image(for userID: String) -> UIImage? { images[userID] }

    /// Shows your own photo straight from the phone, before any network.
    func setMe(userID: String) {
        myID = userID
        if images[userID] == nil, let mine = AvatarStore.load(userID: userID) {
            images[userID] = mine
        }
    }

    /// Fetches photos for these people (skipping recently checked ones), shows any
    /// cached copies right away, and keeps the cache in step with what's online.
    func refresh(userIDs: [String], force: Bool = false) async {
        let now = Date()
        let due = Array(Set(userIDs)).filter { id in
            guard !id.isEmpty, id != myID, !inFlight.contains(id) else { return false }
            if images[id] == nil, let cached = Self.loadCached(id) { images[id] = cached }
            return force || (checkedAt[id].map { now.timeIntervalSince($0) > staleness } ?? true)
        }
        guard !due.isEmpty else { return }
        inFlight.formUnion(due)
        // Unstructured, so a view's task being cancelled doesn't cancel the download.
        await Task { await self.fetch(due) }.value
        inFlight.subtract(due)
    }

    private func fetch(_ ids: [String]) async {
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            let recordIDs = chunk.map { CKRecord.ID(recordName: "profile_\($0)") }
            guard let results = try? await publicDB.records(for: recordIDs, desiredKeys: ["photo"]) else { continue }
            for id in chunk {
                guard let result = results[CKRecord.ID(recordName: "profile_\(id)")] else { continue }
                switch result {
                case .success(let record):
                    if let url = (record["photo"] as? CKAsset)?.fileURL,
                       let data = try? Data(contentsOf: url),
                       let image = UIImage(data: data) {
                        images[id] = image
                        Self.saveCached(data, id)
                    } else {
                        images[id] = nil          // they removed it
                        Self.removeCached(id)
                    }
                    checkedAt[id] = Date()
                case .failure(let error):
                    if (error as? CKError)?.code == .unknownItem {
                        images[id] = nil
                        Self.removeCached(id)
                        checkedAt[id] = Date()
                    }
                }
            }
        }
    }

    // MARK: Your photo

    /// Saves your new photo on the phone, shows it everywhere at once, and uploads it.
    /// If the upload can't happen now, it's retried on the next launch.
    func setMyPhoto(_ image: UIImage, userID: String) async {
        AvatarStore.save(image, userID: userID)
        images[userID] = AvatarStore.load(userID: userID) ?? image
        UserDefaults.standard.set("upload", forKey: Self.pendingKey)
        await syncPending(userID: userID)
    }

    func removeMyPhoto(userID: String) async {
        AvatarStore.delete(userID: userID)
        images[userID] = nil
        UserDefaults.standard.set("remove", forKey: Self.pendingKey)
        await syncPending(userID: userID)
    }

    /// Finishes an upload or removal that didn't reach iCloud earlier.
    func syncPending(userID: String) async {
        guard let pending = UserDefaults.standard.string(forKey: Self.pendingKey) else { return }
        let recordID = CKRecord.ID(recordName: "profile_\(userID)")
        do {
            // The profile record is created at sign-in; if it isn't there yet, try later.
            let record = try await publicDB.record(for: recordID)
            var tempURL: URL?
            if pending == "upload" {
                guard let image = AvatarStore.load(userID: userID),
                      let data = Self.thumbnail(image).jpegData(compressionQuality: 0.8) else {
                    UserDefaults.standard.removeObject(forKey: Self.pendingKey)
                    return
                }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("profile-photo-\(UUID().uuidString).jpg")
                try data.write(to: url)
                tempURL = url
                record["photo"] = CKAsset(fileURL: url)
            } else {
                record["photo"] = nil
            }
            defer { if let tempURL { try? FileManager.default.removeItem(at: tempURL) } }
            _ = try await publicDB.save(record)
            // Only clear it if nothing newer was chosen while this was uploading.
            if UserDefaults.standard.string(forKey: Self.pendingKey) == pending {
                UserDefaults.standard.removeObject(forKey: Self.pendingKey)
            }
        } catch {
            print("[Grounds] Profile photo will sync later: \(error.localizedDescription)")
        }
    }

    /// Forget everything on this phone (account deletion). The online copy goes with
    /// the profile record.
    func clearAll() {
        images = [:]
        checkedAt = [:]
        UserDefaults.standard.removeObject(forKey: Self.pendingKey)
        try? FileManager.default.removeItem(at: Self.cacheFolder)
    }

    // MARK: Files

    /// 400 px is plenty for the largest place it shows (88 pt at 3x is 264 px).
    private static func thumbnail(_ image: UIImage) -> UIImage {
        let side: CGFloat = 400
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * min(1, scale), height: image.size.height * min(1, scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static var cacheFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProfilePhotos", isDirectory: true)
    }

    private static func cacheURL(_ id: String) -> URL {
        cacheFolder.appendingPathComponent(id.replacingOccurrences(of: "/", with: "_") + ".jpg")
    }

    private static func loadCached(_ id: String) -> UIImage? {
        UIImage(contentsOfFile: cacheURL(id).path)
    }

    private static func saveCached(_ data: Data, _ id: String) {
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        try? data.write(to: cacheURL(id), options: .atomic)
    }

    private static func removeCached(_ id: String) {
        try? FileManager.default.removeItem(at: cacheURL(id))
    }
}

/// A person's round photo, or their first initial while there isn't one.
struct UserAvatar: View {
    let userID: String
    let name: String
    var size: CGFloat = 40
    var ring: Color = G.kraftLine
    var ringWidth: CGFloat = 1
    var fill: Color = G.parchment
    @ObservedObject private var photos = ProfilePhotos.shared

    var body: some View {
        Group {
            if let image = photos.image(for: userID) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Circle().fill(fill)
                    Text(String(name.prefix(1)).uppercased())
                        .font(G.serifFixed(size * 0.4, weight: .bold))
                        .foregroundStyle(G.darkRoast)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(ring, lineWidth: ringWidth))
        .accessibilityHidden(true)
    }
}
