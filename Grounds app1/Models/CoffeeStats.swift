import Foundation

/// A person's coffee history, summarized. Pure data: built from real check-ins and
/// the drinks they named in reviews, never estimated.
struct CoffeeStats {
    struct Visit {
        let shopID: String
        let shopName: String
        let date: Date
        let hasPhoto: Bool
    }
    struct MonthCount: Identifiable {
        let month: Date
        let shops: Int
        var id: Date { month }
    }

    let visits: [Visit]
    let drinks: [String]
    /// Reviews this person has posted in Grounds.
    var reviewsWritten: Int = 0

    var checkIns: Int { visits.count }
    var shopsVisited: Int { Set(visits.map(\.shopID)).count }
    var photosShared: Int { visits.filter(\.hasPhoto).count }

    private var days: Set<Date> {
        let cal = Calendar.current
        return Set(visits.map { cal.startOfDay(for: $0.date) })
    }
    var currentStreak: Int { CommunityService.currentStreak(fromDays: days, calendar: .current, today: Date()) }
    var longestStreak: Int { CommunityService.longestStreak(fromDays: days, calendar: .current) }

    /// The shop you've checked in at most, with the count. Nil until there's a repeat visit.
    var regularSpot: (name: String, visits: Int)? {
        let counts = Dictionary(grouping: visits, by: \.shopID)
        guard let top = counts.max(by: { $0.value.count < $1.value.count }), top.value.count > 1 else { return nil }
        return (top.value[0].shopName, top.value.count)
    }

    var favoriteDrink: String? {
        let counts = Dictionary(grouping: drinks, by: { $0 }).mapValues(\.count)
        return counts.max { $0.value < $1.value }?.key
    }

    /// Weekday you check in most, e.g. "Saturday". Nil with fewer than 3 check-ins.
    var busiestDay: String? {
        guard visits.count >= 3 else { return nil }
        let cal = Calendar.current
        let counts = Dictionary(grouping: visits, by: { cal.component(.weekday, from: $0.date) })
        guard let top = counts.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return cal.weekdaySymbols[top.key - 1]
    }

    /// New (first-time) shops per month for the last six months, oldest first.
    var newShopsByMonth: [MonthCount] {
        let cal = Calendar.current
        var firstVisit: [String: Date] = [:]
        for v in visits where firstVisit[v.shopID].map({ v.date < $0 }) ?? true {
            firstVisit[v.shopID] = v.date
        }
        let thisMonth = cal.date(from: cal.dateComponents([.year, .month], from: Date()))!
        return (0..<6).reversed().map { back in
            let month = cal.date(byAdding: .month, value: -back, to: thisMonth)!
            let n = firstVisit.values.filter { cal.isDate($0, equalTo: month, toGranularity: .month) }.count
            return MonthCount(month: month, shops: n)
        }
    }
}
