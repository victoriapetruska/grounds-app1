import Foundation
import CloudKit
import UIKit

/// Push alerts when other people do something involving you, with no server of our
/// own: each alert is a CloudKit query subscription, so CloudKit itself sends the
/// push when a matching record is saved by the other person.
///
/// Every subscription only matches records the *other* person creates, so your own
/// actions never alert you:
/// - a friend request to you (the sender creates it, pending)
/// - an accepted request (the reply, created by whoever accepted; see SocialService)
/// - someone joining from your invite (created by the person who joined)
/// - a battle challenge to you (the challenger creates it, pending)
/// - your battle being accepted (the reply, created by your opponent)
///
/// A decline never alerts anyone.
enum FriendAlerts {
    private static let db = CKContainer(identifier: "iCloud.coffeeground.Grounds-app1").publicCloudDatabase

    nonisolated static let friendsCategory = "grounds.friends"
    nonisolated static let battlesCategory = "grounds.battles"

    /// What's currently set up, so the work only happens when something changes.
    private static let syncedKey = "grounds.pushSubscriptions"

    private struct Spec {
        let id: String
        let recordType: String
        let predicate: NSPredicate
        let messageKey: String      // in Localizable.strings
        let nameField: String       // fills the message's %@
        let category: String
    }

    private static func specs(userID: String, friends: Bool, battles: Bool) -> [Spec] {
        var list: [Spec] = []
        if friends {
            list += [
                Spec(id: "friend-request-\(userID)", recordType: "FriendRequest",
                     predicate: NSPredicate(format: "toUserID == %@ AND status == %@", userID, "pending"),
                     messageKey: "PUSH_FRIEND_REQUEST", nameField: "fromUserName", category: friendsCategory),
                // Replies to your request: from = whoever accepted, to = you. Invite
                // records are also "accepted" but carry viaInvite = 1, so they're left out.
                Spec(id: "friend-accepted-\(userID)", recordType: "FriendRequest",
                     predicate: NSPredicate(format: "toUserID == %@ AND status == %@ AND viaInvite == 0", userID, "accepted"),
                     messageKey: "PUSH_FRIEND_ACCEPTED", nameField: "fromUserName", category: friendsCategory),
                Spec(id: "invite-joined-\(userID)", recordType: "FriendRequest",
                     predicate: NSPredicate(format: "fromUserID == %@ AND viaInvite == 1", userID),
                     messageKey: "PUSH_INVITE_JOINED", nameField: "toUserName", category: friendsCategory),
            ]
        }
        if battles {
            list += [
                Spec(id: "battle-challenge-\(userID)", recordType: "Challenge",
                     predicate: NSPredicate(format: "opponentID == %@ AND status == %@", userID, "pending"),
                     messageKey: "PUSH_BATTLE_CHALLENGE", nameField: "challengerName", category: battlesCategory),
                Spec(id: "battle-accepted-\(userID)", recordType: "Challenge",
                     predicate: NSPredicate(format: "challengerID == %@ AND status == %@", userID, "active"),
                     messageKey: "PUSH_BATTLE_ACCEPTED", nameField: "opponentName", category: battlesCategory),
            ]
        }
        return list
    }

    /// Makes CloudKit's subscriptions match the person's settings. Cheap to call often:
    /// it only talks to CloudKit when the settings or the account changed, or once a week.
    @MainActor
    static func sync(userID: String, friends: Bool, battles: Bool, allowed: Bool) async {
        guard !userID.isEmpty, userID != "me" else { return }   // the testing placeholder has no account
        let wantFriends = allowed && friends
        let wantBattles = allowed && battles
        let signature = "\(userID)|\(wantFriends)|\(wantBattles)"
        let synced = UserDefaults.standard.dictionary(forKey: syncedKey)
        if synced?["signature"] as? String == signature,
           let at = synced?["at"] as? Date, Date().timeIntervalSince(at) < 7 * 86_400 {
            return
        }

        if wantFriends || wantBattles { UIApplication.shared.registerForRemoteNotifications() }

        let wanted = specs(userID: userID, friends: wantFriends, battles: wantBattles)
        let all = specs(userID: userID, friends: true, battles: true).map(\.id)
        let unwanted = all.filter { id in !wanted.contains { $0.id == id } }

        let subscriptions: [CKSubscription] = wanted.map { spec in
            let sub = CKQuerySubscription(recordType: spec.recordType, predicate: spec.predicate,
                                          subscriptionID: spec.id, options: [.firesOnRecordCreation])
            let info = CKSubscription.NotificationInfo()
            info.alertLocalizationKey = spec.messageKey
            info.alertLocalizationArgs = [spec.nameField]
            info.soundName = "default"
            info.category = spec.category
            sub.notificationInfo = info
            return sub
        }
        do {
            let (saved, deleted) = try await db.modifySubscriptions(saving: subscriptions, deleting: unwanted)
            var failed = false
            for (_, result) in saved { if case .failure(let error) = result { failed = true; log(error) } }
            for (_, result) in deleted {
                if case .failure(let error) = result, (error as? CKError)?.code != .unknownItem { failed = true; log(error) }
            }
            if !failed {
                UserDefaults.standard.set(["signature": signature, "at": Date()], forKey: syncedKey)
            }
        } catch {
            log(error)   // tried again next time the app comes forward
        }
    }

    /// Sign out or account deletion: no more alerts to this phone for this account.
    static func removeAll(userID: String) async {
        UserDefaults.standard.removeObject(forKey: syncedKey)
        guard !userID.isEmpty, userID != "me" else { return }
        let ids = specs(userID: userID, friends: true, battles: true).map(\.id)
        _ = try? await db.modifySubscriptions(saving: [], deleting: ids)
    }

    private static func log(_ error: Error) {
        print("[Grounds] Push alerts not set up yet: \(error.localizedDescription)")
    }
}
