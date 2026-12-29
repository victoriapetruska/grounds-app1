import Foundation
import CloudKit
import Combine

struct GroundsUserProfile: Identifiable, Equatable {
    let id: String       // Apple user identifier
    let username: String
    let name: String
    let bio: String
}

enum FriendRequestStatus: String {
    case pending, accepted, declined
}

/// Where you stand with someone, for the Add button in search.
enum FriendStatus {
    case none
    case friends
    case requested                         // you asked; waiting on them
    case theyRequested(FriendRequestRecord) // they asked you
}

struct FriendRequestRecord: Identifiable {
    let id: String        // CKRecord.recordID.recordName
    let fromUserID: String
    let fromUserName: String
    let fromUsername: String
    let toUserID: String
    let toUserName: String
    let toUsername: String
    let status: FriendRequestStatus
    let timestamp: Date
}

/// Real friends, friend requests, and challenges — all stored in CloudKit's public database.
/// Nothing in this file is mock data; everyone found here is a real Grounds user.
@MainActor
class SocialService: ObservableObject {
    @Published private(set) var friends: [GroundsUserProfile] = []
    @Published private(set) var incomingRequests: [FriendRequestRecord] = []
    @Published private(set) var outgoingRequests: [FriendRequestRecord] = []
    @Published private(set) var searchResults: [GroundsUserProfile] = []
    @Published private(set) var challenges: [Challenge] = []
    @Published var errorMessage: String?

    /// Set when the app is opened from an invite link; resolved into `pendingInvite`
    /// once the user is signed in (ContentView only exists for signed-in users).
    @Published var pendingInviteUserID: String?
    /// The inviter's profile, shown in the "Add as friend?" sheet.
    @Published var pendingInvite: GroundsUserProfile?
    /// Shown as an alert when an opened invite can't be used.
    @Published var inviteError: String?

    // MARK: Founding Member goal
    /// Invite links this person actually sent: the share sheet reports when a share
    /// was completed and through which app (Messages, Mail, AirDrop…). Cancelled
    /// shares, Copy, Save and Print don't count.
    @Published private(set) var invitesSentCount = UserDefaults.standard.integer(forKey: SocialService.invitesSentKey)
    /// People who joined through this person's link (shown in their friends list).
    @Published private(set) var invitesJoinedCount = 0
    static let foundingMemberGoal = 5
    static let invitesSentKey = "grounds.invitesSent"
    private static let foundingMemberKey = "grounds.foundingMember"
    private static let invitePromptSeenKey = "grounds.invitePromptSeen"

    /// Sticky once earned.
    var isFoundingMember: Bool {
        invitesSentCount >= Self.foundingMemberGoal
            || UserDefaults.standard.bool(forKey: Self.foundingMemberKey)
    }

    func recordInviteSent() {
        invitesSentCount += 1
        UserDefaults.standard.set(invitesSentCount, forKey: Self.invitesSentKey)
        if invitesSentCount >= Self.foundingMemberGoal {
            UserDefaults.standard.set(true, forKey: Self.foundingMemberKey)
        }
    }

    /// The "Invite 5 coffee lovers" screen shows once after sign-up; skippable.
    var shouldShowInvitePrompt: Bool {
        !UserDefaults.standard.bool(forKey: Self.invitePromptSeenKey) && !isFoundingMember
    }
    func markInvitePromptSeen() {
        UserDefaults.standard.set(true, forKey: Self.invitePromptSeenKey)
    }

    private let container = CKContainer(identifier: "iCloud.coffeeground.Grounds-app1")
    private var publicDB: CKDatabase { container.publicCloudDatabase }

    private static let profileRecordType = "UserProfile"
    private static let friendRequestRecordType = "FriendRequest"
    private static let challengeRecordType = "Challenge"

    /// A CloudKit record type only exists in the schema after its first successful save —
    /// querying it before that returns "did not find record type", which just means "no data
    /// yet", not a real error worth surfacing to the user.
    private func isMissingSchema(_ error: Error) -> Bool {
        (error as? CKError)?.code == .unknownItem
            || error.localizedDescription.contains("did not find record type")
    }

    // MARK: - Profile directory

    /// Makes the current user discoverable by username. Call after sign-in and after bio edits.
    func upsertProfile(userID: String, username: String, name: String, bio: String) async {
        let recordID = CKRecord.ID(recordName: "profile_\(userID)")
        do {
            let record = (try? await publicDB.record(for: recordID))
                ?? CKRecord(recordType: Self.profileRecordType, recordID: recordID)
            record["userID"]   = userID
            record["username"] = username.lowercased()
            record["name"]     = name
            record["bio"]      = bio
            _ = try await publicDB.save(record)
        } catch {
            print("[Grounds] Failed to upsert profile: \(error.localizedDescription)")
        }
    }

    // MARK: - Unique usernames

    static let usernameRecordType = "UsernameClaim"

    /// Lowercase letters, digits and dots, from a display name: "Zoë Smith" → "zoe.smith".
    nonisolated static func usernameBase(from text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let allowed = folded.map { ch -> Character in
            ch.isASCII && (ch.isLetter || ch.isNumber) ? ch : "."
        }
        let parts = String(allowed).split(separator: ".").filter { !$0.isEmpty }
        let base = parts.joined(separator: ".")
        return base.isEmpty ? "coffee.lover" : String(base.prefix(24))
    }

    /// Makes sure this person's @username is theirs alone. Each username is a CloudKit
    /// record named after it, so only one can exist, and only its creator can change
    /// it. Returns the username to use (the same one, or the next free one like
    /// "sam.lee2"), or nil if CloudKit can't be reached (keep the current one; try
    /// again next launch).
    func claimUsername(userID: String, preferred: String) async -> String? {
        let base = Self.usernameBase(from: preferred)
        for attempt in 0..<12 {
            let candidate: String
            switch attempt {
            case 0:     candidate = base
            case 1..<6: candidate = "\(base)\(attempt + 1)"
            default:    candidate = "\(base)\(Int.random(in: 100...9999))"
            }
            let id = CKRecord.ID(recordName: "username_\(candidate)")
            do {
                let existing = try await publicDB.record(for: id)
                if existing["userID"] as? String == userID { return candidate }
                continue    // someone else has it
            } catch let error as CKError where error.code == .unknownItem {
                let claim = CKRecord(recordType: Self.usernameRecordType, recordID: id)
                claim["userID"] = userID
                do {
                    _ = try await publicDB.save(claim)
                    return candidate
                } catch let error as CKError where error.code == .serverRecordChanged {
                    continue    // claimed a moment ago by someone else
                } catch {
                    print("[Grounds] Couldn't claim username: \(error.localizedDescription)")
                    return nil
                }
            } catch {
                print("[Grounds] Couldn't check username: \(error.localizedDescription)")
                return nil
            }
        }
        return nil
    }

    func searchUsers(query: String, excludingUserID: String) async {
        var trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("@") { trimmed.removeFirst() }
        guard trimmed.count >= 2 else { searchResults = []; return }

        // An exact @username always finds its person, however many people use Grounds:
        // each username is its own record (see claimUsername), so it's a direct fetch.
        var exact: GroundsUserProfile?
        if let claim = try? await publicDB.record(for: CKRecord.ID(recordName: "username_\(trimmed)")),
           let userID = claim["userID"] as? String, userID != excludingUserID,
           let profile = await fetchProfile(userID: userID), profile.username == trimmed {
            exact = profile
        }
        guard !Task.isCancelled else { return }

        // BEGINSWITH requires a "Searchable" CloudKit schema index that isn't auto-created,
        // so fetch broadly and filter by prefix locally instead — no CloudKit Dashboard
        // configuration needed. NSPredicate(value: true) looked like the way to do that,
        // but it actually requires the system `recordName` field to be marked Queryable
        // (a schema setting most record types don't have), and fails with "Invalid
        // Arguments" instead of just returning everything. A real-field predicate that's
        // always true — userID is set on every profile — gets "everything" without that.
        let ckQuery = CKQuery(recordType: Self.profileRecordType, predicate: NSPredicate(format: "userID != %@", ""))
        do {
            let (results, _) = try await publicDB.records(matching: ckQuery, resultsLimit: 200)
            guard !Task.isCancelled else { return }   // a newer search replaced this one
            let prefixMatches = results.compactMap { _, result -> GroundsUserProfile? in
                guard let record = try? result.get(),
                      let userID = record["userID"] as? String,
                      userID != excludingUserID,
                      let username = record["username"] as? String,
                      username.hasPrefix(trimmed)
                else { return nil }
                return GroundsUserProfile(
                    id:       userID,
                    username: username,
                    name:     record["name"] as? String ?? "Someone",
                    bio:      record["bio"] as? String ?? ""
                )
            }
            searchResults = Array(([exact].compactMap { $0 } + prefixMatches.filter { $0.id != exact?.id }).prefix(20))
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            if let exact { searchResults = [exact]; return }
            if isMissingSchema(error) { searchResults = [] } else { errorMessage = FriendlyError.message(error, couldnt: "search usernames") }
        }
    }

    // MARK: - Invite links

    /// Hosted on the same GitHub Pages site as the privacy policy (docs/invite.html).
    /// Plain https so it's tappable in Messages, WhatsApp, etc.; the page hands off
    /// to the app via the grounds:// scheme.
    static let inviteBaseURL = "https://joingrounds.app/invite.html"

    func inviteURL(for me: GroundsUserProfile) -> URL {
        var c = URLComponents(string: Self.inviteBaseURL)!
        let firstName = me.name.split(separator: " ").first.map(String.init) ?? ""
        c.queryItems = [URLQueryItem(name: "u", value: me.id)]
        if !firstName.isEmpty { c.queryItems?.append(URLQueryItem(name: "n", value: firstName)) }
        return c.url!
    }

    /// Accepts grounds://invite?u=<id> and the https invite page URL itself.
    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let isScheme = c.scheme == "grounds" && c.host == "invite"
        let isWeb    = c.scheme == "https" && url.absoluteString.hasPrefix(Self.inviteBaseURL)
        guard isScheme || isWeb,
              let id = c.queryItems?.first(where: { $0.name == "u" })?.value,
              !id.isEmpty
        else { return false }
        pendingInviteUserID = id
        return true
    }

    /// Someone's current public profile (name, username, bio), or nil if it can't be read.
    func fetchProfile(userID: String) async -> GroundsUserProfile? {
        guard let record = try? await publicDB.record(for: CKRecord.ID(recordName: "profile_\(userID)")) else { return nil }
        return GroundsUserProfile(
            id:       userID,
            username: record["username"] as? String ?? "",
            name:     record["name"] as? String ?? "A Grounds user",
            bio:      record["bio"] as? String ?? ""
        )
    }

    /// Looks up the inviter's profile. Ignores invites to yourself or existing friends.
    func resolvePendingInvite(myID: String) async {
        guard let inviterID = pendingInviteUserID else { return }
        pendingInviteUserID = nil
        guard inviterID != myID else {
            inviteError = "That's your own invite link. Send it to a friend instead!"
            return
        }
        if friends.contains(where: { $0.id == inviterID }) {
            inviteError = "You're already friends."
            return
        }
        do {
            let record = try await publicDB.record(for: CKRecord.ID(recordName: "profile_\(inviterID)"))
            pendingInvite = GroundsUserProfile(
                id:       inviterID,
                username: record["username"] as? String ?? "",
                name:     record["name"] as? String ?? "A Grounds user",
                bio:      record["bio"] as? String ?? ""
            )
        } catch {
            inviteError = "Couldn't open that invite. Ask your friend to send it again."
        }
    }

    /// The inviter consented by sharing their link, so this creates an already-accepted
    /// friendship instead of a pending request they'd have to approve. The record is
    /// created by the invitee, so it never needs editing by someone who doesn't own it.
    func acceptInvite(from inviter: GroundsUserProfile, me: GroundsUserProfile) async -> Bool {
        let record = CKRecord(recordType: Self.friendRequestRecordType)
        record["fromUserID"]   = inviter.id
        record["fromUserName"] = inviter.name
        record["fromUsername"] = inviter.username
        record["toUserID"]     = me.id
        record["toUserName"]   = me.name
        record["toUsername"]   = me.username
        record["status"]       = FriendRequestStatus.accepted.rawValue
        record["timestamp"]    = Date()
        record["viaInvite"]    = Int64(1)   // counts toward the inviter's Founding Member badge
        do {
            _ = try await publicDB.save(record)
            pendingInvite = nil
            errorMessage = nil
            await fetchFriendsAndRequests(myID: me.id)
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "add that friend")
            return false
        }
    }

    // MARK: - Friend requests

    func friendStatus(with userID: String) -> FriendStatus {
        if friends.contains(where: { $0.id == userID }) { return .friends }
        if let theirs = incomingRequests.first(where: { $0.fromUserID == userID }) { return .theyRequested(theirs) }
        if outgoingRequests.contains(where: { $0.toUserID == userID }) { return .requested }
        return .none
    }

    /// Sends a request unless you're already friends or one is already waiting.
    /// Returns whether you now have a request out (or a friendship) with them.
    @discardableResult
    func sendFriendRequest(from: GroundsUserProfile, to: GroundsUserProfile) async -> Bool {
        switch friendStatus(with: to.id) {
        case .friends, .requested: return true
        case .theyRequested(let theirs):
            // They already asked you, so adding them back just accepts it.
            return await respondToFriendRequest(theirs, accept: true)
        case .none: break
        }
        let record = CKRecord(recordType: Self.friendRequestRecordType)
        record["fromUserID"]   = from.id
        record["fromUserName"] = from.name
        record["fromUsername"] = from.username
        record["toUserID"]     = to.id
        record["toUserName"]   = to.name
        record["toUsername"]   = to.username
        record["status"]       = FriendRequestStatus.pending.rawValue
        record["timestamp"]    = Date()
        do {
            let saved = try await publicDB.save(record)
            outgoingRequests.append(FriendRequestRecord(
                id: saved.recordID.recordName,
                fromUserID: from.id, fromUserName: from.name, fromUsername: from.username,
                toUserID: to.id, toUserName: to.name, toUsername: to.username,
                status: .pending, timestamp: Date()))
            errorMessage = nil
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "send the friend request")
            return false
        }
    }

    /// Record names of replies: CloudKit's public database only lets a record's
    /// creator change it, so whoever answers a request or a challenge saves their own
    /// reply next to the original instead of editing the sender's record.
    nonisolated static let replyPrefix = "resp_"

    @discardableResult
    func respondToFriendRequest(_ request: FriendRequestRecord, accept: Bool) async -> Bool {
        // The reply goes from you (who's answering) back to the person who asked, so
        // their "request accepted" push alert matches it (see FriendAlerts). Only its
        // status is read back; who's who always comes from the original request.
        let record = CKRecord(recordType: Self.friendRequestRecordType,
                              recordID: CKRecord.ID(recordName: Self.replyPrefix + request.id))
        record["fromUserID"]   = request.toUserID
        record["fromUserName"] = request.toUserName
        record["fromUsername"] = request.toUsername
        record["toUserID"]     = request.fromUserID
        record["toUserName"]   = request.fromUserName
        record["toUsername"]   = request.fromUsername
        record["status"]       = (accept ? FriendRequestStatus.accepted : .declined).rawValue
        record["timestamp"]    = Date()
        record["viaInvite"]    = Int64(0)
        do {
            do {
                _ = try await publicDB.save(record)
            } catch let error as CKError where error.code == .serverRecordChanged {
                // Already answered (another device, or a retry): update our own reply.
                let existing = try await publicDB.record(for: record.recordID)
                existing["status"] = record["status"]
                existing["timestamp"] = Date()
                _ = try await publicDB.save(existing)
            }
            incomingRequests.removeAll { $0.id == request.id }
            if accept, !friends.contains(where: { $0.id == request.fromUserID }) {
                friends.append(GroundsUserProfile(id: request.fromUserID, username: request.fromUsername,
                                                  name: request.fromUserName, bio: ""))
            }
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "answer the friend request")
            return false
        }
    }

    func fetchFriendsAndRequests(myID: String) async {
        // CloudKit's query parser rejects some OR predicates across different fields
        // ("invalid predicate: unexpected expression"), so fetch broadly and filter to
        // "involves me" locally. A real-field predicate (timestamp is always set, and
        // it's what we'd index anyway) avoids the recordName-Queryable requirement that
        // NSPredicate(value: true) triggers.
        let query = CKQuery(recordType: Self.friendRequestRecordType,
                             predicate: NSPredicate(format: "timestamp > %@", NSDate(timeIntervalSince1970: 0)))
        do {
            let records = try await allPages(query)
            var friendsList: [GroundsUserProfile] = []
            var incoming: [FriendRequestRecord] = []
            var outgoing: [FriendRequestRecord] = []
            var joinedViaMyInvite = 0

            // Replies to requests, keyed by the request they answer.
            var replies: [String: FriendRequestStatus] = [:]
            for record in records where record.recordID.recordName.hasPrefix(Self.replyPrefix) {
                if let raw = record["status"] as? String, let status = FriendRequestStatus(rawValue: raw) {
                    replies[String(record.recordID.recordName.dropFirst(Self.replyPrefix.count))] = status
                }
            }

            for record in records {
                guard !record.recordID.recordName.hasPrefix(Self.replyPrefix),
                      let fromID = record["fromUserID"] as? String,
                      let fromName = record["fromUserName"] as? String,
                      let fromUsername = record["fromUsername"] as? String,
                      let toID = record["toUserID"] as? String,
                      let toName = record["toUserName"] as? String,
                      let toUsername = record["toUsername"] as? String,
                      let statusRaw = record["status"] as? String,
                      let storedStatus = FriendRequestStatus(rawValue: statusRaw),
                      let timestamp = record["timestamp"] as? Date,
                      fromID == myID || toID == myID
                else { continue }
                // A pending request takes the answer from its reply, if there is one.
                let status = storedStatus == .pending ? (replies[record.recordID.recordName] ?? .pending) : storedStatus

                let req = FriendRequestRecord(
                    id: record.recordID.recordName,
                    fromUserID: fromID, fromUserName: fromName, fromUsername: fromUsername,
                    toUserID: toID, toUserName: toName, toUsername: toUsername,
                    status: status, timestamp: timestamp
                )

                switch status {
                case .accepted:
                    if fromID == myID, (record["viaInvite"] as? Int64) == 1 { joinedViaMyInvite += 1 }
                    let iSent = fromID == myID
                    let friendID = iSent ? toID : fromID
                    // Two people can each have sent a request; list them once.
                    guard !friendsList.contains(where: { $0.id == friendID }) else { continue }
                    friendsList.append(GroundsUserProfile(
                        id:       iSent ? toID : fromID,
                        username: iSent ? toUsername : fromUsername,
                        name:     iSent ? toName : fromName,
                        bio:      ""
                    ))
                case .pending:
                    if toID == myID { incoming.append(req) }
                    else if fromID == myID { outgoing.append(req) }
                case .declined:
                    // Keep showing "Requested" to the sender, so a decline is never
                    // announced and can't be answered with the same request again.
                    if fromID == myID { outgoing.append(req) }
                }
            }
            // Someone who's already a friend never also shows as a request.
            let friendIDs = Set(friendsList.map(\.id))
            incoming.removeAll { friendIDs.contains($0.fromUserID) }
            outgoing.removeAll { friendIDs.contains($0.toUserID) }
            friends = friendsList
            invitesJoinedCount = joinedViaMyInvite
            incomingRequests = incoming
            outgoingRequests = outgoing
            errorMessage = nil
        } catch {
            if isMissingSchema(error) {
                friends = []; incomingRequests = []; outgoingRequests = []
            } else {
                errorMessage = FriendlyError.message(error, couldnt: "load your friends")
            }
        }
    }

    // MARK: - Challenges

    /// Returns true once CloudKit has actually saved it, so the UI only says "sent" when it was.
    @discardableResult
    func createChallenge(_ challenge: Challenge) async -> Bool {
        let record = CKRecord(recordType: Self.challengeRecordType, recordID: CKRecord.ID(recordName: challenge.id))
        record["type"]           = challenge.type.rawValue
        record["duration"]       = challenge.duration.rawValue
        record["startDate"]      = challenge.startDate
        record["endDate"]        = challenge.endDate
        record["status"]         = challenge.status.rawValue
        record["challengerID"]   = challenge.challengerID
        record["challengerName"] = challenge.challengerName
        record["opponentID"]     = challenge.opponentID
        record["opponentName"]   = challenge.opponentName
        do {
            _ = try await publicDB.save(record)
            errorMessage = nil
            return true
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "send the challenge")
            return false
        }
    }

    func respondToChallenge(_ challenge: Challenge, accept: Bool) async {
        // A reply record of our own (see replyPrefix). Accepting starts the clock now
        // and runs it for the full length, however long the challenge waited.
        let now = Date()
        let record = CKRecord(recordType: Self.challengeRecordType,
                              recordID: CKRecord.ID(recordName: Self.replyPrefix + challenge.id))
        record["type"]           = challenge.type.rawValue
        record["duration"]       = challenge.duration.rawValue
        record["startDate"]      = accept ? now : challenge.startDate
        record["endDate"]        = accept
            ? Calendar.current.date(byAdding: .day, value: challenge.duration.rawValue, to: now) ?? challenge.endDate
            : challenge.endDate
        record["status"]         = (accept ? ChallengeStatus.active : .declined).rawValue
        record["challengerID"]   = challenge.challengerID
        record["challengerName"] = challenge.challengerName
        record["opponentID"]     = challenge.opponentID
        record["opponentName"]   = challenge.opponentName
        do {
            do {
                _ = try await publicDB.save(record)
            } catch let error as CKError where error.code == .serverRecordChanged {
                let existing = try await publicDB.record(for: record.recordID)
                for key in ["startDate", "endDate", "status"] { existing[key] = record[key] }
                _ = try await publicDB.save(existing)
            }
        } catch {
            errorMessage = FriendlyError.message(error, couldnt: "answer the challenge")
        }
    }

    func markChallengeCompleted(_ id: String) async {
        let recordID = CKRecord.ID(recordName: id)
        guard let record = try? await publicDB.record(for: recordID) else { return }
        record["status"] = ChallengeStatus.completed.rawValue
        _ = try? await publicDB.save(record)
    }

    /// Every record a query matches, following CloudKit's page cursor, so friends and
    /// battles never drop off once the app has more records than one page holds.
    private func allPages(_ query: CKQuery) async throws -> [CKRecord] {
        var (results, cursor) = try await publicDB.records(
            matching: query, resultsLimit: CKQueryOperation.maximumResults)
        var records = results.compactMap { try? $0.1.get() }
        while let next = cursor {
            (results, cursor) = try await publicDB.records(
                continuingMatchFrom: next, resultsLimit: CKQueryOperation.maximumResults)
            records += results.compactMap { try? $0.1.get() }
        }
        return records
    }

    func fetchChallenges(myID: String) async {
        // Same OR-predicate issue as fetchFriendsAndRequests — fetch broadly, filter locally,
        // using a real-field predicate (startDate) instead of NSPredicate(value: true) so it
        // doesn't need the recordName-Queryable schema setting.
        let query = CKQuery(recordType: Self.challengeRecordType,
                             predicate: NSPredicate(format: "startDate > %@", NSDate(timeIntervalSince1970: 0)))
        query.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: false)]
        do {
            let records = try await allPages(query)
            // The opponent's reply (accept or decline), keyed by the challenge it answers.
            var replies: [String: CKRecord] = [:]
            for record in records where record.recordID.recordName.hasPrefix(Self.replyPrefix) {
                replies[String(record.recordID.recordName.dropFirst(Self.replyPrefix.count))] = record
            }
            challenges = records.compactMap { record in
                guard !record.recordID.recordName.hasPrefix(Self.replyPrefix) else { return nil }
                // The reply sets the dates (accepting restarts the clock) and answers a
                // pending challenge; once the challenger marks it completed, that wins.
                // Who's in it always comes from the original.
                let reply = replies[record.recordID.recordName]
                let answered = reply ?? record
                let storedStatus = (record["status"] as? String).flatMap(ChallengeStatus.init(rawValue:))
                let replyStatus = (reply?["status"] as? String).flatMap(ChallengeStatus.init(rawValue:))
                guard let typeRaw = record["type"] as? String, let type = ChallengeType.stored(typeRaw),
                      let durationRaw = record["duration"] as? Int, let duration = ChallengeDuration(rawValue: durationRaw),
                      let startDate = answered["startDate"] as? Date,
                      let endDate = answered["endDate"] as? Date,
                      let stored = storedStatus,
                      case let status = (stored == .pending ? (replyStatus ?? .pending) : stored),
                      let challengerID = record["challengerID"] as? String,
                      let challengerName = record["challengerName"] as? String,
                      let opponentID = record["opponentID"] as? String,
                      let opponentName = record["opponentName"] as? String,
                      challengerID == myID || opponentID == myID
                else { return nil }

                return Challenge(
                    id: record.recordID.recordName, type: type, duration: duration,
                    startDate: startDate, endDate: endDate, status: status,
                    challengerID: challengerID, challengerName: challengerName, challengerAvatar: nil,
                    opponentID: opponentID, opponentName: opponentName, opponentAvatar: nil,
                    challengerScore: 0, opponentScore: 0   // filled in live by BattlesView from real check-ins
                )
            }
            errorMessage = nil
        } catch {
            if isMissingSchema(error) { challenges = [] } else { errorMessage = FriendlyError.message(error, couldnt: "load challenges") }
        }
    }
}
