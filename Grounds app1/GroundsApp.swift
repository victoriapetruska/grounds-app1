import SwiftUI

@main
struct GroundsApp: App {
    @StateObject private var auth = AuthService()
    @StateObject private var store = SubscriptionManager()
    @StateObject private var community = CommunityService()
    @StateObject private var social = SocialService()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var notifications = NotificationManager()
    @StateObject private var promos = ShopPromoService()

    var body: some Scene {
        WindowGroup {
            Group {
                if auth.isLoggedIn {
                    ContentView()
                } else {
                    OnboardingView()
                }
            }
            .environmentObject(auth)
            .environmentObject(store)
            .environmentObject(community)
            .environmentObject(social)
            .environmentObject(favorites)
            .environmentObject(notifications)
            .environmentObject(promos)
            .preferredColorScheme(.light)
            // Text follows the iPhone's size setting, up to a point where the tighter
            // layouts (pills, tab bar, pins) still hold together.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .onOpenURL { url in social.handleIncomingURL(url) }
            // Also catches the https invite URL if it's ever opened as a universal link.
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { social.handleIncomingURL(url) }
            }
            .onAppear {
                store.attach(auth: auth)
                notifications.attach(auth: auth, community: community, favorites: favorites)
                if auth.isLoggedIn { syncProfile() }
            }
            .onChange(of: auth.isLoggedIn) { _, isLoggedIn in
                guard isLoggedIn else { return }
                syncProfile()
            }
        }
    }

    private func syncProfile() {
        Task {
            // Claim a unique @username first (once per username; remembered after).
            let claimedKey = "grounds.claimedUsername"
            if UserDefaults.standard.string(forKey: claimedKey) != auth.currentUser.username,
               let unique = await social.claimUsername(userID: auth.currentUser.id,
                                                       preferred: auth.currentUser.username) {
                auth.updateUsername(unique)
                UserDefaults.standard.set(unique, forKey: claimedKey)
            }
            await social.upsertProfile(
                userID: auth.currentUser.id, username: auth.currentUser.username,
                name: auth.currentUser.name, bio: auth.currentUser.bio
            )
        }
    }
}
