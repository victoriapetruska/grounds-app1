import Foundation
import Combine
import CoreLocation
import UserNotifications
import UIKit

/// Grounds' notifications. Reminders are scheduled on the phone: streak reminders,
/// saved-spot nudges, the weekly race, a comeback after a quiet week, a battle's last
/// day, and "a shop you haven't tried is nearby" (iOS fires those itself when you
/// arrive, using the normal While Using location permission). Alerts about friends
/// and battles are pushed by CloudKit when the other person acts (see FriendAlerts).
@MainActor
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {

    enum Kind: String, CaseIterable, Identifiable {
        case friends, battles, nearby, streak, saved, weekly
        var id: String { rawValue }
        var title: String {
            switch self {
            case .friends: return "Friends"
            case .battles: return "Battles"
            case .nearby:  return "Shops nearby"
            case .streak:  return "Streak reminders"
            case .saved:   return "Saved spots"
            case .weekly:  return "Weekly race"
            }
        }
        var detail: String {
            switch self {
            case .friends: return "When someone adds you, accepts your request or joins from your invite"
            case .battles: return "When you're challenged, when your challenge is accepted, and a battle's last day"
            case .nearby:  return "When you're near a well-rated shop you haven't tried"
            case .streak:  return "The evening your streak would end"
            case .saved:   return "A few days after you save a shop you haven't visited"
            case .weekly:  return "Before Brew League resets, and after a quiet week"
            }
        }
        /// Sent as they happen, not counted in the one-reminder-a-day limit.
        var isFromPeople: Bool { self == .friends || self == .battles }
        var key: String { "grounds.notify.\(rawValue)" }
    }

    @Published private(set) var status: UNAuthorizationStatus = .notDetermined
    @Published private(set) var enabled: Set<Kind> = []
    /// Set when someone taps a notification about a shop; the map opens it.
    @Published var shopToOpen: CoffeeShop?
    /// Set when someone taps a friends (2) or battles (1) alert; Social opens there.
    @Published var socialSectionToOpen: Int?
    /// Goes up when a friends or battles alert arrives, so those lists reload.
    @Published private(set) var socialChanges = 0

    static let promptSeenKey = "grounds.notifyPromptSeen"
    private static let alertedKey = "grounds.nearbyAlerted"      // shopID → last alerted
    private let center = UNUserNotificationCenter.current()

    private weak var auth: AuthService?
    private weak var community: CommunityService?
    private weak var favorites: FavoritesStore?
    private weak var social: SocialService?
    private var lastShops: [CoffeeShop] = []
    private var lastLocation: CLLocation?
    private var refreshTask: Task<Void, Never>?

    override init() {
        super.init()
        enabled = Set(Kind.allCases.filter { UserDefaults.standard.bool(forKey: $0.key) })
        center.delegate = self
        Task { await updateStatus() }
    }

    func attach(auth: AuthService, community: CommunityService, favorites: FavoritesStore) {
        self.auth = auth
        self.community = community
        self.favorites = favorites
    }

    func attach(social: SocialService) { self.social = social }

    /// Older installs had only the reminder kinds; once someone has said yes to
    /// notifications, friends and battles alerts start on too.
    private func turnOnNewKindsIfAllowed() {
        let migratedKey = "grounds.notify.peopleKindsAdded"
        guard !UserDefaults.standard.bool(forKey: migratedKey),
              status == .authorized || status == .provisional else { return }
        UserDefaults.standard.set(true, forKey: migratedKey)
        for kind in Kind.allCases where kind.isFromPeople { set(kind, on: true, refresh: false) }
    }

    var shouldOfferPrompt: Bool {
        status == .notDetermined && !UserDefaults.standard.bool(forKey: Self.promptSeenKey)
    }

    func updateStatus() async {
        status = await center.notificationSettings().authorizationStatus
        turnOnNewKindsIfAllowed()
    }

    /// Asks iOS once; on yes, turns every kind on.
    @discardableResult
    func requestPermission() async -> Bool {
        UserDefaults.standard.set(true, forKey: Self.promptSeenKey)
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await updateStatus()
        if granted {
            for kind in Kind.allCases { set(kind, on: true, refresh: false) }
            refresh()
        }
        return granted
    }

    func set(_ kind: Kind, on: Bool, refresh doRefresh: Bool = true) {
        UserDefaults.standard.set(on, forKey: kind.key)
        if on { enabled.insert(kind) } else { enabled.remove(kind) }
        if doRefresh { refresh() }
    }

    /// Re-plans everything. Call when shops load, after a check-in or a save, and when
    /// the app comes forward. Coalesced, so bursts of calls do the work once.
    func refresh(shops: [CoffeeShop]? = nil, location: CLLocation? = nil) {
        if let shops, !shops.isEmpty { lastShops = shops }
        if let location { lastLocation = location }
        refreshTask?.cancel()
        refreshTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await reschedule()
        }
    }

    /// Account deletion / sign out: nothing more should arrive.
    func removeAll() {
        center.removeAllPendingNotificationRequests()
        UserDefaults.standard.removeObject(forKey: Self.alertedKey)
        if let id = auth?.currentUser.id {
            Task { await FriendAlerts.removeAll(userID: id) }
        }
    }

    // MARK: - Scheduling

    private func reschedule() async {
        await updateStatus()
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix("grounds.") }
        let allowed = status == .authorized || status == .provisional
        if let auth {
            await FriendAlerts.sync(userID: auth.currentUser.id, friends: enabled.contains(.friends),
                                    battles: enabled.contains(.battles), allowed: allowed)
        }
        guard allowed, let auth, let community, let favorites else {
            center.removePendingNotificationRequests(withIdentifiers: ours)
            return
        }

        let checkIns = await community.fetchCheckIns(forUserID: auth.currentUser.id, limit: 200)
        let visited = Set(checkIns.map(\.shopID))
        let planner = NotificationPlanner(now: Date())
        func shop(_ s: CoffeeShop) -> NotificationPlanner.Shop {
            .init(id: s.id, name: s.name, latitude: s.latitude, longitude: s.longitude, rating: s.rating)
        }

        var timeKinds = Set<NotificationPlanner.Planned.Kind>()
        if enabled.contains(.streak) { timeKinds.insert(.streak) }
        if enabled.contains(.saved)  { timeKinds.insert(.saved) }
        if enabled.contains(.weekly) { timeKinds.formUnion([.weekly, .comeback]) }

        let planned = planner.plan(
            checkInDates: checkIns.map(\.timestamp),
            visitedShopIDs: visited,
            saved: favorites.favorites.map { (shop($0), favorites.savedDate($0.id) ?? Date()) },
            nearbyUnvisitedCount: lastShops.filter { !visited.contains($0.id) }.count,
            hasFriendsOrCheckIns: !checkIns.isEmpty,
            enabled: timeKinds)

        // Nearby: note which earlier alerts have fired (no longer pending), so the same
        // shop isn't suggested again for two weeks.
        var alerted = (UserDefaults.standard.dictionary(forKey: Self.alertedKey) as? [String: Date]) ?? [:]
        let pendingNearby = Set(ours.filter { $0.hasPrefix("grounds.nearby.") })
        for id in (UserDefaults.standard.stringArray(forKey: "grounds.nearbyScheduled") ?? [])
        where !pendingNearby.contains(id) {
            alerted[String(id.dropFirst("grounds.nearby.".count))] = Date()
        }
        let twoWeeksAgo = Date().addingTimeInterval(-14 * 86_400)
        alerted = alerted.filter { $0.value > twoWeeksAgo }
        UserDefaults.standard.set(alerted, forKey: Self.alertedKey)

        let locationOK = [.authorizedWhenInUse, .authorizedAlways].contains(CLLocationManager().authorizationStatus)
        let nearby = enabled.contains(.nearby) && locationOK
            ? planner.nearbyAlerts(
                shops: lastShops.map(shop), visitedShopIDs: visited, recentlyAlerted: Set(alerted.keys),
                userLatitude: lastLocation?.coordinate.latitude, userLongitude: lastLocation?.coordinate.longitude)
            : []

        // Replace everything we scheduled before with the fresh plan.
        center.removePendingNotificationRequests(withIdentifiers: ours)
        let shopsByID = Dictionary((lastShops + favorites.favorites).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for p in planned {
            let content = makeContent(title: p.title, body: p.body, shop: p.shopID.flatMap { shopsByID[$0] })
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "grounds.\(p.id)", content: content, trigger: trigger))
        }
        var scheduledNearby: [String] = []
        for a in nearby {
            let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: a.latitude, longitude: a.longitude),
                                          radius: 150, identifier: a.id)
            region.notifyOnEntry = true
            region.notifyOnExit = false
            let content = makeContent(title: a.title, body: a.body, shop: shopsByID[a.shopID])
            let id = "grounds.\(a.id)"
            try? await center.add(UNNotificationRequest(
                identifier: id, content: content,
                trigger: UNLocationNotificationTrigger(region: region, repeats: false)))
            scheduledNearby.append(id)
        }
        UserDefaults.standard.set(scheduledNearby, forKey: "grounds.nearbyScheduled")

        // Battles: a heads-up the day before each active battle ends.
        if enabled.contains(.battles), let social {
            for battle in battleReminders(social.challenges, myID: auth.currentUser.id) {
                let content = makeContent(title: battle.title, body: battle.body, shop: nil)
                content.categoryIdentifier = FriendAlerts.battlesCategory
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: battle.fire)
                try? await center.add(UNNotificationRequest(
                    identifier: "grounds.battle.\(battle.id)", content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
        #if DEBUG
        print("[Grounds] Notifications planned: \(planned.map { "\($0.id)@\($0.fireDate)" }) nearby: \(nearby.map(\.shopID))")
        #endif
    }

    /// The day before an active battle ends, at a reasonable hour (10am to 7pm).
    private func battleReminders(_ challenges: [Challenge], myID: String)
        -> [(id: String, fire: Date, title: String, body: String)] {
        let now = Date()
        let cal = Calendar.current
        return challenges.compactMap { c in
            guard c.status == .active, c.challengerID == myID || c.opponentID == myID,
                  var fire = cal.date(byAdding: .day, value: -1, to: c.endDate) else { return nil }
            let hour = cal.component(.hour, from: fire)
            if hour < 10 { fire = cal.date(bySettingHour: 10, minute: 0, second: 0, of: fire) ?? fire }
            if hour >= 19 { fire = cal.date(bySettingHour: 18, minute: 0, second: 0, of: fire) ?? fire }
            guard fire > now.addingTimeInterval(60) else { return nil }
            let them = c.challengerID == myID ? c.opponentName : c.challengerName
            let first = them.split(separator: " ").first.map(String.init) ?? them
            return (c.id, fire, "Your battle with \(first) ends tomorrow",
                    "One more check-in could decide it. See where you stand in Brew League.")
        }
    }

    private func makeContent(title: String, body: String, shop: CoffeeShop?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let shop, let data = try? JSONEncoder().encode(shop) {
            content.userInfo = ["shop": data]
        }
        return content
    }

    // MARK: - Delegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let category = notification.request.content.categoryIdentifier
        if category == FriendAlerts.friendsCategory || category == FriendAlerts.battlesCategory {
            await MainActor.run { socialChanges += 1 }   // reload while it's on screen
        }
        return [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let data = content.userInfo["shop"] as? Data
        let category = content.categoryIdentifier
        await MainActor.run {
            if let data, let shop = try? JSONDecoder().decode(CoffeeShop.self, from: data) {
                shopToOpen = shop
            } else if category == FriendAlerts.friendsCategory {
                socialChanges += 1
                socialSectionToOpen = 2
            } else if category == FriendAlerts.battlesCategory {
                socialChanges += 1
                socialSectionToOpen = 1
            }
        }
    }
}
