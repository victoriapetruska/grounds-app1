import SwiftUI

@main
struct GroundsApp: App {
    @StateObject private var auth = AuthService()
    @StateObject private var store = SubscriptionManager()
    @StateObject private var community = CommunityService()
    @StateObject private var social = SocialService()
    @StateObject private var favorites = FavoritesStore()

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
            await social.upsertProfile(
                userID: auth.currentUser.id, username: auth.currentUser.username,
                name: auth.currentUser.name, bio: auth.currentUser.bio
            )
        }
    }
}
