import Foundation

/// A check-in waiting to be uploaded to CloudKit.
struct PendingCheckIn: Codable, Identifiable {
    let id: String
    let shopID: String
    let shopName: String
    let userID: String
    let userName: String
    let timestamp: Date
    let caption: String?
}

/// Check-ins saved on the phone until CloudKit confirms them, in Application
/// Support/Outbox (kept across launches and updates). Each is a small JSON file
/// plus its photo, removed once uploaded.
enum CheckInOutbox {
    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Outbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func jsonURL(for id: String) -> URL { folder.appendingPathComponent("\(id).json") }
    static func photoURL(for id: String) -> URL { folder.appendingPathComponent("\(id).jpg") }

    static func add(_ item: PendingCheckIn, photo: Data?) {
        if let photo { try? photo.write(to: photoURL(for: item.id), options: .atomic) }
        if let data = try? JSONEncoder().encode(item) {
            try? data.write(to: jsonURL(for: item.id), options: .atomic)
        }
    }

    /// Oldest first, so check-ins upload in the order they happened.
    static func all() -> [PendingCheckIn] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(PendingCheckIn.self, from: Data(contentsOf: $0)) }
            .sorted { $0.timestamp < $1.timestamp }
    }

    static func remove(_ id: String) {
        try? FileManager.default.removeItem(at: jsonURL(for: id))
        try? FileManager.default.removeItem(at: photoURL(for: id))
    }

    /// Delete account: drop anything not yet uploaded.
    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }
}
