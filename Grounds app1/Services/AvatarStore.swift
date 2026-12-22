import UIKit

/// The person's profile photo, kept on the phone in Application Support (which iOS
/// keeps across launches and updates, and includes in device backups). Found by
/// account ID every time instead of by a saved file path, because the app's folder
/// path can change on updates and reinstalls.
enum AvatarStore {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Avatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func url(for userID: String) -> URL {
        let safe = userID.replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent("\(safe).jpg")
    }

    /// Earlier builds saved to Documents/avatar_<id>.jpg.
    private static func legacyURL(for userID: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("avatar_\(userID).jpg")
    }

    static func load(userID: String) -> UIImage? {
        let current = url(for: userID)
        if !FileManager.default.fileExists(atPath: current.path) {
            let legacy = legacyURL(for: userID)
            if FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.moveItem(at: legacy, to: current)
            }
        }
        return UIImage(contentsOfFile: current.path)
    }

    /// Square-ish, at most 1024 px, so it stays small on disk.
    @discardableResult
    static func save(_ image: UIImage, userID: String) -> Bool {
        let longEdge = max(image.size.width, image.size.height)
        let scale = min(1, 1024 / max(longEdge, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return false }
        do {
            try data.write(to: url(for: userID), options: [.atomic])
            return true
        } catch {
            print("[Grounds] Couldn't save profile photo: \(error.localizedDescription)")
            return false
        }
    }

    static func delete(userID: String) {
        try? FileManager.default.removeItem(at: url(for: userID))
        try? FileManager.default.removeItem(at: legacyURL(for: userID))
    }
}
