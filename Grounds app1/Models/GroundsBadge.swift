import Foundation

/// Badges anyone can earn, each from real activity: check-ins, shops, reviews,
/// streaks and friends. Nothing is awarded for opening the app.
struct GroundsBadge: Identifiable, Equatable {
    enum Metric { case checkIns, shops, streak, reviews, friends, invitesJoined }

    let id: String
    let name: String
    let detail: String
    let icon: String
    let metric: Metric
    let goal: Int

    static let all: [GroundsBadge] = [
        .init(id: "first_sip",   name: "First sip",    detail: "Check in at your first shop",   icon: "cup.and.saucer.fill", metric: .checkIns, goal: 1),
        .init(id: "on_a_roll",   name: "On a roll",    detail: "Check in 3 days in a row",       icon: "flame.fill",          metric: .streak,   goal: 3),
        .init(id: "explorer",    name: "Explorer",     detail: "Visit 10 different shops",       icon: "map.fill",            metric: .shops,    goal: 10),
        .init(id: "regular",     name: "Regular",      detail: "Check in 10 times",              icon: "star.fill",           metric: .checkIns, goal: 10),
        .init(id: "critic",      name: "Critic",       detail: "Write 5 reviews",                icon: "pencil.line",         metric: .reviews,  goal: 5),
        .init(id: "good_company",name: "Good company", detail: "Add 5 friends",                  icon: "person.2.fill",       metric: .friends,  goal: 5),
        .init(id: "trailblazer", name: "Trailblazer",  detail: "Visit 25 different shops",       icon: "flag.fill",           metric: .shops,    goal: 25),
        .init(id: "century",     name: "Century",      detail: "Check in 100 times",             icon: "rosette",             metric: .checkIns, goal: 100),
        .init(id: "founding",    name: "Founding member", detail: "Invite \(SocialService.foundingMemberGoal) friends who join Grounds",
              icon: "seal.fill", metric: .invitesJoined, goal: SocialService.foundingMemberGoal),
    ]

    /// Where someone stands on this badge, capped at the goal.
    func progress(stats: CoffeeStats?, friends: Int, invitesJoined: Int = 0) -> Int {
        let value: Int
        switch metric {
        case .checkIns: value = stats?.checkIns ?? 0
        case .shops:    value = stats?.shopsVisited ?? 0
        case .streak:   value = stats?.longestStreak ?? 0
        case .reviews:  value = stats?.reviewsWritten ?? 0
        case .friends:  value = friends
        case .invitesJoined: value = invitesJoined
        }
        return min(value, goal)
    }

    func isEarned(stats: CoffeeStats?, friends: Int, invitesJoined: Int = 0) -> Bool {
        progress(stats: stats, friends: friends, invitesJoined: invitesJoined) >= goal
    }
}
