import Foundation
import CloudKit
import UIKit
import Combine

struct CommunityCheckIn: Identifiable {
    let id: String
    let shopID: String
    let shopName: String
    let userName: String
    let timestamp: Date
    let photoURL: URL?
    let caption: String?
}

/// A photo this person posted: on a check-in or in a review.
struct MyPhoto: Identifiable, Hashable {
    let id: String
    let url: URL
    let shopID: String
    let shopName: String
    let date: Date
    let caption: String?
    let fromReview: Bool
}

struct MyPosts {
    var photos: [MyPhoto] = []
    var reviews: [Review] = []
    var shopNames: [String: String] = [:]
}

/// Real per-user stats aggregated from CloudKit check-in records — no invented numbers.
struct CommunityLeaderboardEntry: Identifiable {
    let id: String          // Apple user identifier (stable, unlike userName)
    let userName: String
    let totalCheckIns: Int
    let totalShopsVisited: Int
    let weeklyCheckIns: Int
    let weeklyShopsVisited: Int
    let weeklyPhotos: Int
    let totalPhotos: Int
    let currentStreak: Int
    let longestStreak: Int
}

/// Stores check-ins (with optional photos) in CloudKit's public database so every
/// user's visits are visible to the community — this is the app's only real backend.
@MainActor
class CommunityService: ObservableObject {
    @Published private(set) var recentCheckIns: [CommunityCheckIn] = []
    @Published private(set) var leaderboard: [CommunityLeaderboardEntry] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let container = CKContainer(identifier: "iCloud.coffeeground.Grounds-app1")
    private var publicDB: CKDatabase { container.publicCloudDatabase }

    private static let recordType = "CheckIn"

    /// A "match everything" predicate that's safe against CloudKit's queryable-index
    /// requirements. NSPredicate(value: true) triggers a server-side check on the
    /// system `recordName` field's Queryable index, which isn't enabled for every
    /// record type's schema (and enabling it is a CloudKit Dashboard change, not a
    /// code one). Filtering on `timestamp` — already indexed since it's the sort key —
    /// gets the same "return everything" result without that requirement.
    private static var matchAllPredicate: NSPredicate {
        NSPredicate(format: "timestamp > %@", NSDate(timeIntervalSince1970: 0))
    }

    func isICloudAvailable() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    /// Posts a check-in to the community feed. It's saved on the phone FIRST (with
    /// its photo), then uploaded; if the upload fails (no signal, iCloud signed out,
    /// app closed mid-upload) it stays queued and is retried automatically, so a
    /// check-in and its photo are never lost.
    func postCheckIn(shopID: String, shopName: String, userID: String, userName: String, photo: UIImage?, caption: String?) async {
        let pending = PendingCheckIn(id: UUID().uuidString, shopID: shopID, shopName: shopName,
                                     userID: userID, userName: userName, timestamp: Date(),
                                     caption: caption?.isEmpty == false ? caption : nil)
        CheckInOutbox.add(pending, photo: photo.flatMap(Self.reviewPhotoData))
        pendingUploads = CheckInOutbox.all().count
        await uploadPendingCheckIns()
    }

    /// Check-ins saved on the phone that haven't reached CloudKit yet.
    @Published private(set) var pendingUploads = CheckInOutbox.all().count
    private var isUploading = false

    /// Uploads queued check-ins. Called after each check-in, at launch and whenever
    /// the app comes back to the foreground.
    func uploadPendingCheckIns() async {
        guard !isUploading else { return }
        let queue = CheckInOutbox.all()
        pendingUploads = queue.count
        guard !queue.isEmpty else { return }
        isUploading = true
        defer { isUploading = false }

        guard await isICloudAvailable() else {
            errorMessage = "Your check-in is saved on this phone. Sign in to iCloud in Settings and it'll be shared automatically."
            return
        }

        var uploaded = 0
        for item in queue {
            // A fixed record name per check-in makes retries safe: if an earlier
            // attempt actually reached CloudKit, the retry is recognized, not duplicated.
            let record = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: "checkin_\(item.id)"))
            record["shopID"]    = item.shopID
            record["shopName"]  = item.shopName
            record["userID"]    = item.userID
            record["userName"]  = item.userName
            record["timestamp"] = item.timestamp
            if let caption = item.caption { record["caption"] = caption }
            let photoURL = CheckInOutbox.photoURL(for: item.id)
            let hasPhoto = FileManager.default.fileExists(atPath: photoURL.path)
            record["hasPhoto"] = hasPhoto ? 1 : 0
            if hasPhoto { record["photo"] = CKAsset(fileURL: photoURL) }

            do {
                _ = try await publicDB.save(record)
                CheckInOutbox.remove(item.id)
                uploaded += 1
            } catch let error as CKError where error.code == .serverRecordChanged {
                CheckInOutbox.remove(item.id)   // already uploaded by an earlier try
                uploaded += 1
            } catch {
                errorMessage = "Your check-in is saved on this phone and will upload when you're back online."
                print("[Grounds] Check-in upload failed, kept for retry: \(error)")
                break
            }
        }
        pendingUploads = CheckInOutbox.all().count
        if uploaded > 0 {
            if pendingUploads == 0 { errorMessage = nil }
            // Refresh published state so every screen (Profile, leaderboard, feed)
            // reflects the new check-ins right away.
            async let leaderboardRefresh: () = fetchLeaderboard()
            async let recentRefresh: () = fetchRecentCheckIns()
            _ = await (leaderboardRefresh, recentRefresh)
        }
    }

    // MARK: - Your posts (Profile)

    /// Every photo and review this person has posted, for their Profile. Uses the
    /// same indexes as the stats screen: their check-ins by userID, then photos and
    /// reviews fetched directly by record name (reviews need a check-in, and their
    /// record names are predictable), so no new CloudKit index is needed.
    func myPosts(userID: String) async throws -> MyPosts {
        let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(format: "userID == %@", userID))
        let keys = ["shopID", "shopName", "timestamp", "hasPhoto", "caption"]
        var (results, cursor) = try await publicDB.records(
            matching: query, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
        var checkIns = results.compactMap { try? $1.get() }
        while let next = cursor {
            (results, cursor) = try await publicDB.records(
                continuingMatchFrom: next, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
            checkIns += results.compactMap { try? $1.get() }
        }

        var shopNames: [String: String] = [:]
        for r in checkIns {
            if let id = r["shopID"] as? String, shopNames[id] == nil { shopNames[id] = r["shopName"] as? String }
        }

        // Check-in photos
        var photos: [MyPhoto] = []
        let withPhotos = checkIns.filter { ($0["hasPhoto"] as? Int ?? 0) == 1 }
        for chunk in Self.chunks(withPhotos.map(\.recordID), of: 100) {
            let fetched = try await publicDB.records(for: chunk, desiredKeys: ["photo"])
            for r in withPhotos where chunk.contains(r.recordID) {
                guard let full = try? fetched[r.recordID]?.get(),
                      let url = (full["photo"] as? CKAsset)?.fileURL else { continue }
                photos.append(MyPhoto(id: r.recordID.recordName, url: url,
                                      shopID: r["shopID"] as? String ?? "",
                                      shopName: r["shopName"] as? String ?? "A coffee shop",
                                      date: r["timestamp"] as? Date ?? r.creationDate ?? Date(),
                                      caption: r["caption"] as? String, fromReview: false))
            }
        }

        // Reviews (and their photos)
        var reviews: [Review] = []
        let reviewIDs = shopNames.keys.map { Self.reviewRecordID(shopID: $0, userID: userID) }
        for chunk in Self.chunks(reviewIDs, of: 100) {
            let fetched = try await publicDB.records(for: chunk)
            for (_, result) in fetched {
                guard let r = try? result.get(), let shopID = r["shopID"] as? String,
                      let body = r["body"] as? String else { continue }
                let urls = (r["photos"] as? [CKAsset] ?? []).compactMap(\.fileURL)
                let date = r["timestamp"] as? Date ?? r.creationDate ?? Date()
                reviews.append(Review(
                    id: r.recordID.recordName, shopID: shopID, userID: userID,
                    userName: r["userName"] as? String ?? "You", userAvatar: nil,
                    rating: Double(r["rating"] as? Int64 ?? 0), title: r["title"] as? String ?? "",
                    body: body, photoURLs: urls.map(\.absoluteString), videoURL: nil, date: date,
                    likes: 0, isVerifiedVisit: true, isFromGrounds: true, drink: r["drink"] as? String))
                for (i, url) in urls.enumerated() {
                    photos.append(MyPhoto(id: "\(r.recordID.recordName)_\(i)", url: url, shopID: shopID,
                                          shopName: shopNames[shopID] ?? "A coffee shop", date: date,
                                          caption: nil, fromReview: true))
                }
            }
        }
        return MyPosts(photos: photos.sorted { $0.date > $1.date },
                       reviews: reviews.sorted { $0.date > $1.date },
                       shopNames: shopNames)
    }

    private nonisolated static func chunks<T>(_ items: [T], of size: Int) -> [[T]] {
        stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }

    /// Real score for one participant of a Battle challenge, computed live from their check-ins
    /// within the challenge window — never a stored/stale number.
    func metricScore(forUserID userID: String, type: ChallengeType, from: Date, to: Date) async -> Int {
        let predicate = NSPredicate(format: "userID == %@ AND timestamp >= %@ AND timestamp <= %@", userID, from as NSDate, to as NSDate)
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        do {
            let (results, _) = try await publicDB.records(
                matching: query,
                desiredKeys: ["shopID", "timestamp", "hasPhoto"],
                resultsLimit: CKQueryOperation.maximumResults
            )
            let records = results.compactMap { try? $1.get() }

            switch type {
            case .shops:
                // Every shop Grounds surfaces is already independent (chains are filtered).
                return Set(records.compactMap { $0["shopID"] as? String }).count
            case .photos:
                return records.filter { ($0["hasPhoto"] as? Int ?? 0) == 1 }.count
            case .checkIns:
                return records.count
            case .streak:
                let calendar = Calendar.current
                let days = Set(records.compactMap { ($0["timestamp"] as? Date).map { calendar.startOfDay(for: $0) } })
                return Self.longestStreak(fromDays: days, calendar: calendar)
            }
        } catch {
            return 0
        }
    }

    /// Real check-in count for a shop, straight from CloudKit — never a made-up number.
    // MARK: - Coffee Bar (visitor-reported machine, syrups, etc.)

    private static let coffeeBarRecordType = "CoffeeBarReport"

    /// All visitors' reports for a shop. Needs `shopID` marked Queryable on the
    /// CoffeeBarReport record type in the CloudKit Dashboard before production,
    /// same as CheckIn.
    func coffeeBarReports(forShopID shopID: String) async -> [CoffeeBarReport] {
        let query = CKQuery(recordType: Self.coffeeBarRecordType,
                            predicate: NSPredicate(format: "shopID == %@", shopID))
        do {
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: 200)
            return results.compactMap { _, result in
                guard let r = try? result.get(), let userID = r["userID"] as? String else { return nil }
                return CoffeeBarReport(
                    shopID: shopID, userID: userID,
                    machine: r["machine"] as? String,
                    houseSyrups: (r["houseSyrups"] as? Int64).map { $0 != 0 },
                    roastsInHouse: (r["roastsInHouse"] as? Int64).map { $0 != 0 },
                    pourOver: (r["pourOver"] as? Int64).map { $0 != 0 }
                )
            }
        } catch {
            return []
        }
    }

    /// One report per user per shop (fixed record name), so editing replaces your
    /// earlier answer instead of stacking votes.
    func saveCoffeeBarReport(_ report: CoffeeBarReport) async -> Bool {
        let id = CKRecord.ID(recordName: "coffeebar_\(report.shopID)_\(report.userID)")
        do {
            let record = (try? await publicDB.record(for: id))
                ?? CKRecord(recordType: Self.coffeeBarRecordType, recordID: id)
            record["shopID"] = report.shopID
            record["userID"] = report.userID
            record["machine"] = report.machine
            record["houseSyrups"] = report.houseSyrups.map { Int64($0 ? 1 : 0) }
            record["roastsInHouse"] = report.roastsInHouse.map { Int64($0 ? 1 : 0) }
            record["pourOver"] = report.pourOver.map { Int64($0 ? 1 : 0) }
            record["timestamp"] = Date()
            _ = try await publicDB.save(record)
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "save the coffee details")
            return false
        }
    }

    // MARK: - Coffee stats (Pro)

    /// Everything the stats screen shows, computed from this person's real check-ins
    /// (every page of them) plus the drinks named in their own reviews.
    func coffeeStats(userID: String) async throws -> CoffeeStats {
        let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(format: "userID == %@", userID))
        let keys = ["shopID", "shopName", "timestamp", "hasPhoto"]
        var (results, cursor) = try await publicDB.records(
            matching: query, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
        var records = results.compactMap { try? $1.get() }
        while let next = cursor {
            (results, cursor) = try await publicDB.records(
                continuingMatchFrom: next, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
            records += results.compactMap { try? $1.get() }
        }

        let visits: [CoffeeStats.Visit] = records.compactMap { r in
            guard let shopID = r["shopID"] as? String, let date = r["timestamp"] as? Date else { return nil }
            return .init(shopID: shopID, shopName: r["shopName"] as? String ?? "A coffee shop",
                         date: date, hasPhoto: (r["hasPhoto"] as? Int ?? 0) == 1)
        }

        // Reviews need a check-in and have predictable record names, so the drinks
        // can be fetched directly without another index.
        let reviewIDs = Set(visits.map(\.shopID)).map(Self.reviewRecordIDForStats(userID: userID))
        var drinks: [String] = []
        var reviewCount = 0
        if !reviewIDs.isEmpty,
           let fetched = try? await publicDB.records(for: reviewIDs, desiredKeys: ["drink"]) {
            let reviews = fetched.values.compactMap { try? $0.get() }
            reviewCount = reviews.count
            drinks = reviews.compactMap { $0["drink"] as? String }
        }
        return CoffeeStats(visits: visits, drinks: drinks, reviewsWritten: reviewCount)
    }

    private static func reviewRecordIDForStats(userID: String) -> (String) -> CKRecord.ID {
        { shopID in CKRecord.ID(recordName: "review_\(shopID)_\(userID)") }
    }

    // MARK: - Reviews (written in Grounds, stored in CloudKit)

    private static let reviewRecordType = "ShopReview"

    /// One review per person per shop: a fixed record name means posting again
    /// updates your review instead of adding a second one. Public-database records
    /// can only be changed or deleted by the person who created them.
    private static func reviewRecordID(shopID: String, userID: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "review_\(shopID)_\(userID)")
    }

    /// Every Grounds review for a shop, newest first. Needs `shopID` marked
    /// Queryable on the ShopReview record type in the CloudKit Dashboard.
    func reviews(forShopID shopID: String) async -> [Review] {
        let query = CKQuery(recordType: Self.reviewRecordType,
                            predicate: NSPredicate(format: "shopID == %@", shopID))
        do {
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: 200)
            return results.compactMap { id, result -> Review? in
                guard let r = try? result.get(),
                      let userID = r["userID"] as? String,
                      let body = r["body"] as? String else { return nil }
                return Review(
                    id: id.recordName,
                    shopID: shopID,
                    userID: userID,
                    userName: r["userName"] as? String ?? "Grounds member",
                    userAvatar: nil,
                    rating: Double(r["rating"] as? Int64 ?? 0),
                    title: r["title"] as? String ?? "",
                    body: body,
                    photoURLs: (r["photos"] as? [CKAsset] ?? []).compactMap { $0.fileURL?.absoluteString },
                    videoURL: nil,
                    date: r["timestamp"] as? Date ?? r.creationDate ?? Date(),
                    likes: 0,
                    isVerifiedVisit: true,   // only people who checked in can post one
                    isFromGrounds: true,
                    drink: r["drink"] as? String
                )
            }
            .sorted { $0.date > $1.date }
        } catch {
            if !Self.isMissingRecordType(error) {
                print("[Grounds] Couldn't load reviews: \(error)")
            }
            return []
        }
    }

    /// - Parameter newPhotos: nil keeps the review's current photos; an empty array
    ///   removes them; otherwise they replace them (up to 3, a Pro perk).
    func saveReview(_ review: Review, newPhotos: [UIImage]? = nil) async -> Bool {
        guard ContentFilter.isClean(review.title + " " + review.body + " " + (review.drink ?? "")) else {
            errorMessage = ContentFilter.reviewMessage
            return false
        }
        guard await isICloudAvailable() else {
            errorMessage = "Sign in to iCloud in Settings to post reviews."
            return false
        }
        let id = Self.reviewRecordID(shopID: review.shopID, userID: review.userID)
        do {
            let record = (try? await publicDB.record(for: id))
                ?? CKRecord(recordType: Self.reviewRecordType, recordID: id)
            record["shopID"]    = review.shopID
            record["userID"]    = review.userID
            record["userName"]  = review.userName
            record["rating"]    = Int64(review.rating)
            record["title"]     = review.title.isEmpty ? nil : review.title
            record["body"]      = review.body
            record["drink"]     = review.drink
            record["timestamp"] = Date()
            var tempFiles: [URL] = []
            if let newPhotos {
                let assets: [CKAsset] = newPhotos.prefix(3).compactMap { image in
                    guard let data = Self.reviewPhotoData(image) else { return nil }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                    guard (try? data.write(to: url)) != nil else { return nil }
                    tempFiles.append(url)
                    return CKAsset(fileURL: url)
                }
                record["photos"] = assets.isEmpty ? nil : assets
            }
            defer { tempFiles.forEach { try? FileManager.default.removeItem(at: $0) } }
            _ = try await publicDB.save(record)
            errorMessage = nil
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "post your review")
            return false
        }
    }

    /// Long edge 1600px, JPEG: sharp on any iPhone, small enough to load quickly.
    private static func reviewPhotoData(_ image: UIImage) -> Data? {
        let longEdge = max(image.size.width, image.size.height)
        let scale = min(1, 1600 / max(longEdge, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }

    func deleteReview(shopID: String, userID: String) async -> Bool {
        do {
            _ = try await publicDB.deleteRecord(withID: Self.reviewRecordID(shopID: shopID, userID: userID))
            errorMessage = nil
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "delete your review")
            return false
        }
    }

    /// Whether this person has ever checked in at this shop: the gate for reviewing
    /// it and for adding Coffee Bar details. Uses the same indexed fields as
    /// `checkInCount` and `fetchCheckIns`.
    func hasCheckedIn(userID: String, shopID: String) async -> Bool {
        let predicate = NSPredicate(format: "userID == %@ AND shopID == %@", userID, shopID)
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        do {
            let (results, _) = try await publicDB.records(matching: query, desiredKeys: [], resultsLimit: 1)
            return !results.isEmpty
        } catch {
            return false
        }
    }

    /// Before the record type exists in the schema, queries fail with "did not find
    /// record type". That just means "no reviews yet", not an error to show.
    private static func isMissingRecordType(_ error: Error) -> Bool {
        (error as? CKError)?.code == .unknownItem
            || error.localizedDescription.contains("did not find record type")
    }

    func checkInCount(forShopID shopID: String) async -> Int {
        let predicate = NSPredicate(format: "shopID == %@", shopID)
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        do {
            let (results, _) = try await publicDB.records(
                matching: query,
                desiredKeys: [],   // we only need the count, not the field values
                resultsLimit: CKQueryOperation.maximumResults
            )
            return results.count
        } catch {
            return 0
        }
    }

    func fetchRecentCheckIns(limit: Int = 30) async {
        isLoading = true
        defer { isLoading = false }

        let query = CKQuery(recordType: Self.recordType, predicate: Self.matchAllPredicate)
        query.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]

        do {
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: limit)
            recentCheckIns = results.compactMap { _, result in
                guard let record = try? result.get() else { return nil }
                let photoURL = (record["photo"] as? CKAsset)?.fileURL
                return CommunityCheckIn(
                    id:        record.recordID.recordName,
                    shopID:    record["shopID"] as? String ?? "",
                    shopName:  record["shopName"] as? String ?? "a coffee shop",
                    userName:  record["userName"] as? String ?? "Someone",
                    timestamp: record["timestamp"] as? Date ?? Date(),
                    photoURL:  photoURL,
                    caption:   record["caption"] as? String
                )
            }
            errorMessage = nil
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "load recent check-ins")
        }
    }

    /// Real check-in history for one user — powers the Profile screen's activity feed and
    /// stamp card. Single-field equality predicate, same safe pattern as checkInCount(forShopID:).
    func fetchCheckIns(forUserID userID: String, limit: Int = 30) async -> [CommunityCheckIn] {
        let predicate = NSPredicate(format: "userID == %@", userID)
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
        do {
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: limit)
            return results.compactMap { _, result in
                guard let record = try? result.get() else { return nil }
                let photoURL = (record["photo"] as? CKAsset)?.fileURL
                return CommunityCheckIn(
                    id:        record.recordID.recordName,
                    shopID:    record["shopID"] as? String ?? "",
                    shopName:  record["shopName"] as? String ?? "a coffee shop",
                    userName:  record["userName"] as? String ?? "Someone",
                    timestamp: record["timestamp"] as? Date ?? Date(),
                    photoURL:  photoURL,
                    caption:   record["caption"] as? String
                )
            }
        } catch {
            return []
        }
    }

    /// Real global leaderboard: aggregates every user's check-ins into weekly counts and
    /// consecutive-day streaks. Not a "friends" leaderboard — there's no friend graph — but
    /// every number here is computed from real check-in records, not invented.
    func fetchLeaderboard(limit: Int = 1000) async {
        let query = CKQuery(recordType: Self.recordType, predicate: Self.matchAllPredicate)
        query.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]

        do {
            let (results, _) = try await publicDB.records(
                matching: query,
                desiredKeys: ["userID", "userName", "shopID", "timestamp", "hasPhoto"],
                resultsLimit: limit
            )

            struct RawCheckIn { let date: Date; let shopID: String; let hasPhoto: Bool }
            var byUser: [String: (name: String, checkIns: [RawCheckIn])] = [:]

            for (_, result) in results {
                guard let record = try? result.get(),
                      let userID = record["userID"] as? String else { continue }
                let name = record["userName"] as? String ?? "Someone"
                let date = record["timestamp"] as? Date ?? Date()
                let shopID = record["shopID"] as? String ?? ""
                let hasPhoto = (record["hasPhoto"] as? Int ?? 0) == 1
                byUser[userID, default: (name, [])].checkIns.append(RawCheckIn(date: date, shopID: shopID, hasPhoto: hasPhoto))
                byUser[userID]?.name = name   // keep most recent display name
            }

            let calendar = Calendar.current
            let now = Date()
            let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now

            leaderboard = byUser.map { userID, entry in
                let checkIns = entry.checkIns
                let weekly = checkIns.filter { $0.date >= weekAgo }
                let uniqueDays = Set(checkIns.map { calendar.startOfDay(for: $0.date) })

                return CommunityLeaderboardEntry(
                    id:                 userID,
                    userName:           entry.name,
                    totalCheckIns:      checkIns.count,
                    totalShopsVisited:  Set(checkIns.map(\.shopID)).count,
                    weeklyCheckIns:     weekly.count,
                    weeklyShopsVisited: Set(weekly.map(\.shopID)).count,
                    weeklyPhotos:       weekly.filter(\.hasPhoto).count,
                    totalPhotos:        checkIns.filter(\.hasPhoto).count,
                    currentStreak:      Self.currentStreak(fromDays: uniqueDays, calendar: calendar, today: now),
                    longestStreak:      Self.longestStreak(fromDays: uniqueDays, calendar: calendar)
                )
            }
            errorMessage = nil
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "load the league")
        }
    }

    #if DEBUG
    /// Screenshots: `-debugFakeLeague YES` fills the board with sample people.
    func debugSeedLeaderboard(myID: String, myName: String) {
        let people = [(myID, myName, 4, 3), ("debug_friend", "Sam Rivera", 6, 5), ("debug_other", "Jordan Lee", 2, 1)]
        leaderboard = people.map { id, name, shops, streak in
            CommunityLeaderboardEntry(id: id, userName: name, totalCheckIns: shops * 2, totalShopsVisited: shops,
                                      weeklyCheckIns: shops, weeklyShopsVisited: shops, weeklyPhotos: 1,
                                      totalPhotos: 2, currentStreak: streak, longestStreak: streak)
        }
    }
    #endif

    /// Consecutive days ending today or yesterday (a streak stays "active" the day after a visit).
    nonisolated static func currentStreak(fromDays days: Set<Date>, calendar: Calendar, today: Date) -> Int {
        var streak = 0
        var cursor = calendar.startOfDay(for: today)
        if !days.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor), days.contains(yesterday) else {
                return 0
            }
            cursor = yesterday
        }
        while days.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    /// Longest run of consecutive days anywhere in the history.
    nonisolated static func longestStreak(fromDays days: Set<Date>, calendar: Calendar) -> Int {
        guard !days.isEmpty else { return 0 }
        let sorted = days.sorted()
        var longest = 1
        var current = 1
        for i in 1..<sorted.count {
            if let expected = calendar.date(byAdding: .day, value: 1, to: sorted[i - 1]), expected == sorted[i] {
                current += 1
                longest = max(longest, current)
            } else {
                current = 1
            }
        }
        return longest
    }
}
