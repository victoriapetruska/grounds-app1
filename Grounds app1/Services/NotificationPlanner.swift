import Foundation

/// Decides which notifications to schedule. Pure: no system calls, so the rules are
/// easy to reason about and test. Everything here comes from real data on the phone:
/// check-ins, saved spots and the shops loaded around the person.
nonisolated struct NotificationPlanner {

    struct Shop {
        let id: String
        let name: String
        let latitude: Double
        let longitude: Double
        let rating: Double?
    }

    struct Planned: Equatable {
        enum Kind: Int { case streak = 0, saved, weekly, comeback }   // lower = more important
        let id: String
        let kind: Kind
        let title: String
        let body: String
        let fireDate: Date
        var shopID: String? = nil
    }

    struct NearbyAlert: Equatable {
        let id: String
        let shopID: String
        let title: String
        let body: String
        let latitude: Double
        let longitude: Double
    }

    var now: Date
    var calendar: Calendar = .current

    // MARK: Time-based (at most one per calendar day)

    func plan(checkInDates: [Date],
              visitedShopIDs: Set<String>,
              saved: [(shop: Shop, savedAt: Date)],
              nearbyUnvisitedCount: Int,
              hasFriendsOrCheckIns: Bool,
              enabled: Set<Planned.Kind>) -> [Planned] {
        var candidates: [Planned] = []

        if enabled.contains(.streak), let s = streakReminder(checkInDates) { candidates.append(s) }
        if enabled.contains(.saved) {
            candidates += saved
                .filter { !visitedShopIDs.contains($0.shop.id) }
                .compactMap { savedNudge(shop: $0.shop, savedAt: $0.savedAt) }
        }
        if enabled.contains(.weekly), hasFriendsOrCheckIns, let w = weeklyRace() { candidates.append(w) }
        if enabled.contains(.comeback), let c = comeback(unvisited: nearbyUnvisitedCount) { candidates.append(c) }

        // Most important first, then the earliest. One per day, never in the past.
        let ordered = candidates
            .sorted { ($0.kind.rawValue, $0.fireDate) < ($1.kind.rawValue, $1.fireDate) }
        var takenDays = Set<Date>()
        var result: [Planned] = []
        for p in ordered {
            // A streak or the weekly race is tied to its day; a saved-spot nudge or a
            // comeback can wait, so it moves to the next free day (up to 3 days later).
            let canShift = p.kind == .saved || p.kind == .comeback
            for shift in 0...(canShift ? 3 : 0) {
                guard let date = calendar.date(byAdding: .day, value: shift, to: p.fireDate) else { break }
                let day = calendar.startOfDay(for: date)
                if date <= now || takenDays.contains(day) { continue }
                takenDays.insert(day)
                let moved = Planned(id: p.id, kind: p.kind, title: p.title, body: p.body, fireDate: date, shopID: p.shopID)
                result.append(moved)
                break
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    /// The evening a streak of 2+ days would end: tonight if the last check-in was
    /// yesterday, tomorrow night if it was today.
    func streakReminder(_ dates: [Date]) -> Planned? {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        let streak = CommunityService.currentStreak(fromDays: days, calendar: calendar, today: now)
        guard streak >= 2 else { return nil }
        let today = calendar.startOfDay(for: now)
        let endDay = days.contains(today) ? calendar.date(byAdding: .day, value: 1, to: today)! : today
        guard let fire = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: endDay) else { return nil }
        return Planned(
            id: "streak", kind: .streak,
            title: "Your \(streak)-day streak ends tonight",
            body: streak == 2
                ? "Check in today to make it 3 days and earn the On a roll badge."
                : "One coffee anywhere keeps it going.",
            fireDate: fire)
    }

    /// Four days after saving a shop you haven't been to, at 10am.
    func savedNudge(shop: Shop, savedAt: Date) -> Planned? {
        guard let day = calendar.date(byAdding: .day, value: 4, to: calendar.startOfDay(for: savedAt)),
              let fire = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) else { return nil }
        return Planned(
            id: "saved.\(shop.id)", kind: .saved,
            title: "Still thinking about \(shop.name)?",
            body: "You saved it a few days ago. Today's a good day to finally try it.",
            fireDate: fire, shopID: shop.id)
    }

    /// Saturday 11am: Brew League's week starts over on Sunday.
    func weeklyRace() -> Planned? {
        var comps = DateComponents()
        comps.weekday = 7; comps.hour = 11; comps.minute = 0
        guard let fire = calendar.nextDate(after: now, matching: comps, matchingPolicy: .nextTime) else { return nil }
        return Planned(
            id: "weekly", kind: .weekly,
            title: "Brew League resets tomorrow",
            body: "One more new shop this week could move you up the rankings.",
            fireDate: fire)
    }

    /// Six days from now at noon. Opening the app pushes it out again, so it only
    /// arrives after a quiet week.
    func comeback(unvisited: Int) -> Planned? {
        guard let day = calendar.date(byAdding: .day, value: 6, to: calendar.startOfDay(for: now)),
              let fire = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) else { return nil }
        return Planned(
            id: "comeback", kind: .comeback,
            title: "Ready for a new spot?",
            body: unvisited >= 3
                ? "\(unvisited) coffee shops near you are still waiting for your first visit."
                : "There's always another great cup nearby. See what's around you.",
            fireDate: fire)
    }

    // MARK: Location-based

    /// Well-rated shops near you that you've never checked in at. iOS fires each one
    /// by itself when you walk within about 150 m, even with the app closed.
    func nearbyAlerts(shops: [Shop], visitedShopIDs: Set<String>, recentlyAlerted: Set<String>,
                      userLatitude: Double?, userLongitude: Double?, limit: Int = 8) -> [NearbyAlert] {
        func distance(_ s: Shop) -> Double {
            guard let lat = userLatitude, let lon = userLongitude else { return 0 }
            let dLat = (s.latitude - lat) * 111_000
            let dLon = (s.longitude - lon) * 111_000 * cos(lat * .pi / 180)
            return (dLat * dLat + dLon * dLon).squareRoot()
        }
        return shops
            .filter { !visitedShopIDs.contains($0.id) && !recentlyAlerted.contains($0.id) }
            .filter { ($0.rating ?? 0) >= 4.3 && distance($0) <= 5_000 }
            .sorted { (($0.rating ?? 0), -distance($0)) > (($1.rating ?? 0), -distance($1)) }
            .prefix(limit)
            .map { s in
                let rated = s.rating.map { String(format: " Rated %.1f on Google Maps.", $0) } ?? ""
                return NearbyAlert(
                    id: "nearby.\(s.id)", shopID: s.id,
                    title: "\(s.name) is nearby",
                    body: "It's a few minutes away and you haven't been yet.\(rated) Check it out?",
                    latitude: s.latitude, longitude: s.longitude)
            }
    }
}
