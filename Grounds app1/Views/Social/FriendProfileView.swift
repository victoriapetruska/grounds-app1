import SwiftUI

/// A friend's profile: who they are, how they're doing, where they've been,
/// and everything they've posted. All of it is already public on Grounds
/// (check-ins and reviews show on shop pages), so nothing new is exposed.
struct FriendProfileView: View {
    private let initial: GroundsUserProfile
    /// The friends list only stores names, so the latest bio and name load here.
    @State private var loaded: GroundsUserProfile?
    private var profile: GroundsUserProfile { loaded ?? initial }

    init(profile: GroundsUserProfile) { self.initial = profile }

    @EnvironmentObject var community: CommunityService
    @EnvironmentObject var social: SocialService
    @EnvironmentObject var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var stats: CoffeeStats?
    @State private var posts: MyPosts?
    @State private var myShopIDs: Set<String> = []
    @State private var isLoading = true
    @State private var failed = false

    private var firstName: String {
        profile.name.split(separator: " ").first.map(String.init) ?? profile.name
    }

    /// Only badges that come from their check-ins and reviews; friend and invite
    /// counts aren't public, so those badges aren't shown here.
    private var earnedBadges: [GroundsBadge] {
        GroundsBadge.all.filter { badge in
            switch badge.metric {
            case .friends, .invitesSent: return false
            default: return badge.isEarned(stats: stats, friends: 0)
            }
        }
    }

    private var recentVisits: [CoffeeStats.Visit] {
        Array((stats?.visits ?? []).sorted { $0.date > $1.date }.prefix(5))
    }

    private var sharedShops: Int {
        guard let stats else { return 0 }
        return Set(stats.visits.map(\.shopID)).intersection(myShopIDs).count
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    statsRow
                    if !earnedBadges.isEmpty { badges }
                    if !recentVisits.isEmpty { visits }
                    YourPostsSection(posts: posts, isLoading: isLoading && posts == nil,
                                     failed: failed, ownerName: firstName) {
                        Task { await load() }
                    }
                    if let stats, stats.checkIns == 0 {
                        PaperCard {
                            Text("\(firstName) hasn't checked in anywhere yet. Challenge them to a battle to get them going.")
                                .font(G.sans(14))
                                .foregroundStyle(G.lightRoast)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .background(G.parchment)
            .navigationTitle("@\(profile.username)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task(id: initial.id) { await load() }
    }

    // MARK: Sections

    private var header: some View {
        VStack(spacing: 8) {
            UserAvatar(userID: initial.id, name: profile.name, size: 88, ring: G.stampRed, ringWidth: 2)
            Text(profile.name)
                .font(G.serif(26, weight: .bold))
                .foregroundStyle(G.darkRoast)
                .multilineTextAlignment(.center)
            if !profile.bio.isEmpty {
                Text(profile.bio)
                    .font(G.sans(15))
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)
            }
            if sharedShops > 0 {
                Label(sharedShops == 1 ? "You've both been to 1 shop" : "You've both been to \(sharedShops) shops",
                      systemImage: "cup.and.saucer.fill")
                    .font(G.sans(12, weight: .medium))
                    .foregroundStyle(G.stampRed)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(G.stampRed.opacity(0.08), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            stat(stats?.checkIns, "Check-ins")
            divider
            stat(stats?.shopsVisited, "Shops")
            divider
            stat(stats?.currentStreak, "Day streak")
            divider
            stat(stats?.reviewsWritten, "Reviews")
        }
        .padding(.vertical, 14)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }

    private var divider: some View {
        Rectangle().fill(G.kraftLine).frame(width: 1, height: 32)
    }

    private func stat(_ value: Int?, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value.map(String.init) ?? "–")
                .font(G.mono(18))
                .foregroundStyle(G.darkRoast)
                .redacted(reason: value == nil && isLoading ? .placeholder : [])
            Text(label)
                .font(G.sans(11))
                .foregroundStyle(G.lightRoast)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var badges: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaperSectionHeader("Badges", subtitle: "\(earnedBadges.count) earned")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(earnedBadges) { badge in
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(G.stampRed)
                                Circle().strokeBorder(G.stampRed.opacity(0.35), lineWidth: 1.5).padding(-4)
                                Image(systemName: badge.icon)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(G.parchment)
                            }
                            .frame(width: 50, height: 50)
                            .rotationEffect(.degrees(-6))
                            Text(badge.name)
                                .font(G.sans(11, weight: .semibold))
                                .foregroundStyle(G.darkRoast)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(badge.name). \(badge.detail).")
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private var visits: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaperSectionHeader("Recent visits")
            VStack(spacing: 0) {
                ForEach(Array(recentVisits.enumerated()), id: \.offset) { i, visit in
                    HStack(spacing: 10) {
                        Image(systemName: visit.hasPhoto ? "camera.fill" : "mappin")
                            .font(.system(size: 12))
                            .foregroundStyle(G.stampRed)
                            .frame(width: 18)
                        Text(visit.shopName)
                            .font(G.sans(14, weight: .medium))
                            .foregroundStyle(G.darkRoast)
                            .lineLimit(1)
                        Spacer()
                        Text(visit.date.formatted(.relative(presentation: .named)))
                            .font(G.sans(12))
                            .foregroundStyle(G.lightRoast)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    if i < recentVisits.count - 1 {
                        Rectangle().fill(G.kraftLine).frame(height: 1).padding(.leading, 42)
                    }
                }
            }
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        }
    }

    // MARK: Loading

    private func load() async {
        #if DEBUG
        if profile.id == Self.debugProfile.id {
            (stats, posts, myShopIDs, isLoading) = Self.debugData()
            return
        }
        #endif
        isLoading = true
        failed = false
        async let profileTask = social.fetchProfile(userID: initial.id)
        async let photoTask: Void = ProfilePhotos.shared.refresh(userIDs: [initial.id], force: true)
        async let statsTask = try? community.coffeeStats(userID: profile.id)
        async let mineTask = try? community.coffeeStats(userID: auth.currentUser.id)
        do {
            posts = try await community.myPosts(userID: profile.id)
        } catch {
            failed = posts == nil
        }
        stats = await statsTask
        if let mine = await mineTask { myShopIDs = Set(mine.visits.map(\.shopID)) }
        if let fresh = await profileTask, !fresh.username.isEmpty { loaded = fresh }
        await photoTask
        if stats == nil && posts == nil { failed = true }
        isLoading = false
    }
}

#if DEBUG
extension FriendProfileView {
    static let debugProfile = GroundsUserProfile(
        id: "debug_friend", username: "samsips", name: "Sam Rivera",
        bio: "Cortado person. Will drive 20 minutes for good pastries.")

    static func debugData() -> (CoffeeStats?, MyPosts?, Set<String>, Bool) {
        let day: (Int) -> Date = { Calendar.current.date(byAdding: .day, value: -$0, to: Date())! }
        let shops = [("a", "La Finca Coffee & Bakery"), ("b", "Heritage Coffee"), ("c", "Sol's Cup"),
                     ("d", "Yiayia's Coffeehouse"), ("e", "Summer Moon Coffee")]
        var visits: [CoffeeStats.Visit] = []
        for i in 0..<14 {
            let s = shops[i % shops.count]
            visits.append(.init(shopID: s.0, shopName: s.1, date: day(i), hasPhoto: i % 3 == 0))
        }
        let review = Review(id: "r1", shopID: "a", userID: "debug_friend", userName: "Sam Rivera", userAvatar: nil,
                            rating: 5, title: "Best cortado in Frisco", body: "Silky, balanced, and the pastries are unreal.",
                            photoURLs: [], videoURL: nil, date: day(2), likes: 0, isVerifiedVisit: true,
                            isFromGrounds: true, drink: "Cortado")
        let posts = MyPosts(photos: [], reviews: [review], shopNames: Dictionary(uniqueKeysWithValues: shops))
        return (CoffeeStats(visits: visits, drinks: ["Cortado"], reviewsWritten: 1), posts, ["a", "b"], false)
    }
}
#endif
