import Foundation
import CloudKit

/// Permanently deletes a person's Grounds account: everything they created in
/// CloudKit's public database, plus what the app keeps on the phone.
/// (App Store Review Guideline 5.1.1(v): apps with sign-in must offer this in-app.)
///
/// CloudKit only lets the creator of a public record delete it, so records someone
/// else created that mention this person (e.g. a battle a friend started against
/// them) are skipped rather than treated as failures.
@MainActor
enum AccountDeletion {

    private static let db = CKContainer(identifier: "iCloud.coffeeground.Grounds-app1").publicCloudDatabase

    static func deleteAccount(userID: String, username: String) async throws {
        var ids: [CKRecord.ID] = []

        // Check-ins, and from them the shops this person could have reviewed or
        // described: reviews and Coffee Bar notes need a check-in, and both use
        // fixed record names built from the shop and user IDs.
        let checkIns = try await allRecords(
            type: "CheckIn",
            predicate: NSPredicate(format: "userID == %@", userID),
            keys: ["shopID"]
        )
        ids += checkIns.map(\.recordID)
        let shopIDs = Set(checkIns.compactMap { $0["shopID"] as? String })
        for shopID in shopIDs {
            ids.append(CKRecord.ID(recordName: "review_\(shopID)_\(userID)"))
            ids.append(CKRecord.ID(recordName: "coffeebar_\(shopID)_\(userID)"))
        }

        // Friend requests and battles this person is part of.
        let requests = try await allRecords(
            type: "FriendRequest",
            predicate: NSPredicate(format: "timestamp > %@", NSDate(timeIntervalSince1970: 0)),
            keys: ["fromUserID", "toUserID"]
        )
        ids += requests
            .filter { $0["fromUserID"] as? String == userID || $0["toUserID"] as? String == userID }
            .map(\.recordID)

        let battles = try await allRecords(
            type: "Challenge",
            predicate: NSPredicate(format: "startDate > %@", NSDate(timeIntervalSince1970: 0)),
            keys: ["challengerID", "opponentID"]
        )
        ids += battles
            .filter { $0["challengerID"] as? String == userID || $0["opponentID"] as? String == userID }
            .map(\.recordID)

        // The public profile goes last, so a failure part-way leaves it searchable
        // and the person can simply try again.
        ids.append(CKRecord.ID(recordName: "username_\(username)"))
        ids.append(CKRecord.ID(recordName: "profile_\(userID)"))

        try await delete(ids)
        clearLocalData(userID: userID)
    }

    // MARK: - CloudKit helpers

    /// Every matching record, following CloudKit's paging cursor. A record type
    /// that doesn't exist yet just means there's nothing to delete.
    private static func allRecords(type: String, predicate: NSPredicate, keys: [String]) async throws -> [CKRecord] {
        let query = CKQuery(recordType: type, predicate: predicate)
        do {
            var (results, cursor) = try await db.records(
                matching: query, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
            var records = results.compactMap { try? $1.get() }
            while let next = cursor {
                (results, cursor) = try await db.records(
                    continuingMatchFrom: next, desiredKeys: keys, resultsLimit: CKQueryOperation.maximumResults)
                records += results.compactMap { try? $1.get() }
            }
            return records
        } catch {
            if isMissing(error) { return [] }
            throw error
        }
    }

    /// Deletes in batches. "Already gone" and "not yours to delete" are fine;
    /// anything else (offline, iCloud signed out) stops so the person can retry.
    private static func delete(_ ids: [CKRecord.ID]) async throws {
        let unique = Array(Set(ids))
        for start in stride(from: 0, to: unique.count, by: 200) {
            let batch = Array(unique[start..<min(start + 200, unique.count)])
            let (_, deleteResults) = try await db.modifyRecords(
                saving: [], deleting: batch, savePolicy: .changedKeys, atomically: false)
            for (_, result) in deleteResults {
                if case .failure(let error) = result,
                   !isMissing(error),
                   (error as? CKError)?.code != .permissionFailure {
                    throw error
                }
            }
        }
    }

    private static func isMissing(_ error: Error) -> Bool {
        (error as? CKError)?.code == .unknownItem
            || error.localizedDescription.contains("did not find record type")
    }

    // MARK: - On the phone

    private static func clearLocalData(userID: String) {
        let defaults = UserDefaults.standard
        for key in ["grounds.favoriteShops", "grounds.foundingMember",
                    "grounds.invitePromptSeen", "hiddenReviewerIDs",
                    "grounds.spotLists", "grounds.tipsGiven",
                    "grounds.tourSeen", "grounds.claimedUsername",
                    "grounds.savedDates", "grounds.invitesSent", "grounds.nearbyAlerted", "grounds.nearbyScheduled",
                    "grounds.notifyPromptSeen", "grounds.notify.nearby", "grounds.notify.streak",
                    "grounds.notify.saved", "grounds.notify.weekly"] {
            defaults.removeObject(forKey: key)
        }
        AvatarStore.delete(userID: userID)
        ProfilePhotos.shared.clearAll()
        CheckInOutbox.removeAll()
    }
}
