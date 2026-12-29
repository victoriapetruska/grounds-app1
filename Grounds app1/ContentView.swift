import SwiftUI

/// The tab bar's real rendered height (including its own safe-area-consuming bottom
/// padding), measured live rather than guessed — a hardcoded constant here previously
/// didn't match the actual height, leaving a gap where the map showed through between
/// the nearby panel's bottom edge and the tab bar's top edge.
private struct TabBarHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 100
}
extension EnvironmentValues {
    var tabBarHeight: CGFloat {
        get { self[TabBarHeightKey.self] }
        set { self[TabBarHeightKey.self] = newValue }
    }
    /// Switches the main tab (0 Explore, 1 Social, 2 Profile), e.g. from an empty
    /// state's "Find coffee nearby" button.
    @Entry var selectTab: (Int) -> Void = { _ in }
}

struct ContentView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService
    @EnvironmentObject var notifications: NotificationManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var community: CommunityService
    @Environment(\.scenePhase) private var scenePhase
    @State private var showNotificationPrompt = false
    @State private var selectedTab = 0
    @State private var tabBarHeight: CGFloat = TabBarHeightKey.defaultValue
    @State private var showInviteGoal = false
    /// Shown once, at first login (and again from Profile › Take the tour again).
    @AppStorage("grounds.tourSeen") private var tourSeen = false
    @State private var tourStep: TourStep?

    var body: some View {
        ZStack(alignment: .bottom) {
            // ── Tab content ──────────────────────────────────────────────────
            // Plain conditional switch (not TabView) so each tab's content can
            // truly bleed edge-to-edge — TabView's .page style adds its own
            // safe-area insets that fight full-screen content like the map.
            Group {
                switch selectedTab {
                case 0: MapTabView()
                case 1: SocialTabView()
                default: ProfileTabView()
                }
            }
            .environment(\.tabBarHeight, tabBarHeight)
            .environment(\.selectTab, { i in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedTab = i }
            })
            .environment(\.tourFocus, tourStep?.anchor)
            .environment(\.startTour, { go(to: .welcome) })

            // ── Custom tab bar ───────────────────────────────────────────────
            GroundsTabBar(selectedTab: $selectedTab)
                .sensoryFeedback(.selection, trigger: selectedTab)
                .background(
                    GeometryReader { geo in
                        Color.clear.onAppear { tabBarHeight = geo.size.height }
                            .onChange(of: geo.size.height) { _, h in tabBarHeight = h }
                    }
                )
        }
        .ignoresSafeArea(edges: .bottom)
        .overlayPreferenceValue(TourAnchorKey.self) { anchors in
            if let step = tourStep {
                TourOverlay(
                    step: step,
                    spotlight: step.anchor.flatMap { anchors[$0] },
                    onNext: {
                        if let next = step.next { go(to: next) } else { finishTour() }
                    },
                    onSkip: finishTour
                )
                .transition(.opacity)
            }
        }
        .sensoryFeedback(.selection, trigger: tourStep)
        // Invite links can arrive before sign-in; ContentView only exists once signed
        // in, so resolving here naturally waits until there's a user to befriend.
        .task(id: social.pendingInviteUserID) {
            await social.resolvePendingInvite(myID: auth.currentUser.id)
        }
        // "Invite 5 coffee lovers" — once after sign-up, skippable. Held back if the
        // app was opened from someone's invite, so the two screens don't collide.
        // Check-ins saved on the phone during an earlier session upload at launch.
        .task { await community.uploadPendingCheckIns() }
        // Your photo shows at once everywhere; an upload that didn't finish retries.
        .task(id: auth.currentUser.id) {
            ProfilePhotos.shared.setMe(userID: auth.currentUser.id)
            await ProfilePhotos.shared.syncPending(userID: auth.currentUser.id)
        }
        .task {
            notifications.attach(social: social)
            await social.fetchFriendsAndRequests(myID: auth.currentUser.id)
            Task { await social.fetchChallenges(myID: auth.currentUser.id) }   // for battle reminders
            try? await Task.sleep(for: .seconds(0.6))
            // New here: the tour comes first; the invite prompt waits until it's done.
            if !tourSeen, social.pendingInviteUserID == nil, social.pendingInvite == nil {
                go(to: .welcome)
            } else {
                offerInviteGoal()
            }
        }
        .fullScreenCover(isPresented: $showInviteGoal, onDismiss: offerNotifications) { InviteGoalView() }
        // Once, after the tour and invite screen: would they like notifications?
        .sheet(isPresented: $showNotificationPrompt) {
            NotificationPromptView().presentationDetents([.fraction(0.72)])
        }
        // A tapped notification about a shop opens it on the map.
        .onChange(of: notifications.shopToOpen?.id) { _, id in
            if id != nil, tourStep == nil { selectedTab = 0 }
        }
        // A tapped friends or battles alert opens Social; Social picks the section.
        .onChange(of: notifications.socialSectionToOpen) { _, section in
            if section != nil, tourStep == nil { selectedTab = 1 }
        }
        .onChange(of: notifications.socialChanges) { _, _ in
            Task {
                await social.fetchFriendsAndRequests(myID: auth.currentUser.id)
                await social.fetchChallenges(myID: auth.currentUser.id)
            }
        }
        // Battle reminders follow the battles: new, accepted or finished.
        .onChange(of: social.challenges.map { "\($0.id)\($0.status.rawValue)" }) { _, _ in
            notifications.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                notifications.refresh()
                Task { await community.uploadPendingCheckIns() }   // retry queued check-ins
                Task { await ProfilePhotos.shared.syncPending(userID: auth.currentUser.id) }
            }
        }
        .onChange(of: favorites.favorites.map(\.id)) { _, _ in notifications.refresh() }
        .sheet(item: $social.pendingInvite) { inviter in
            InviteAcceptView(inviter: inviter) { selectedTab = 1 }
                .presentationDetents([.medium])
        }
        .alert("Invite", isPresented: Binding(
            get: { social.inviteError != nil },
            set: { if !$0 { social.inviteError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(social.inviteError ?? "")
        }
    }

    private func go(to step: TourStep) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
            selectedTab = step.tab
            tourStep = step
        }
    }

    private func finishTour() {
        tourSeen = true
        withAnimation(.easeOut(duration: 0.25)) {
            tourStep = nil
            selectedTab = 0
        }
        offerInviteGoal()
    }

    private func offerInviteGoal() {
        if social.shouldShowInvitePrompt,
           social.pendingInviteUserID == nil, social.pendingInvite == nil {
            showInviteGoal = true
        } else {
            offerNotifications()
        }
    }

    private func offerNotifications() {
        Task {
            await notifications.updateStatus()
            try? await Task.sleep(for: .seconds(0.4))
            if notifications.shouldOfferPrompt { showNotificationPrompt = true }
        }
    }
}

// MARK: - Custom Tab Bar
struct GroundsTabBar: View {
    @Binding var selectedTab: Int

    private let tabs: [(icon: String, label: String)] = [
        ("map.fill",      "Explore"),
        ("person.2.fill", "Social"),
        ("person.fill",   "Profile"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs.indices, id: \.self) { i in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        selectedTab = i
                    }
                } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            // Active pill background — same stamp red used everywhere
                            // else as the app's single accent
                            if selectedTab == i {
                                Capsule()
                                    .fill(G.stampRed)
                                    .frame(width: 52, height: 28)
                                    .transition(.scale.combined(with: .opacity))
                            }
                            Image(systemName: tabs[i].icon)
                                .font(.system(size: 16, weight: selectedTab == i ? .semibold : .regular))
                                .foregroundStyle(selectedTab == i ? G.parchment : G.lightRoast)
                        }
                        Text(tabs[i].label)
                            .font(G.sans(10, weight: .medium))
                            .foregroundStyle(selectedTab == i ? G.stampRed : G.lightRoast)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 28)
        .background(G.parchment)
    }
}
