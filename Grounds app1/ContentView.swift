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
    // Debug builds can open on a given tab for screenshots:
    // `simctl launch … -debugStartTab 2`. Compiled out of release builds.
    @State private var selectedTab: Int = {
        #if DEBUG
        return UserDefaults.standard.integer(forKey: "debugStartTab")
        #else
        return 0
        #endif
    }()
    @State private var tabBarHeight: CGFloat = TabBarHeightKey.defaultValue
    @State private var showInviteGoal = false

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
        // Invite links can arrive before sign-in; ContentView only exists once signed
        // in, so resolving here naturally waits until there's a user to befriend.
        .task(id: social.pendingInviteUserID) {
            await social.resolvePendingInvite(myID: auth.currentUser.id)
        }
        // "Invite 5 coffee lovers" — once after sign-up, skippable. Held back if the
        // app was opened from someone's invite, so the two screens don't collide.
        .task {
            await social.fetchFriendsAndRequests(myID: auth.currentUser.id)
            try? await Task.sleep(for: .seconds(0.6))
            if social.shouldShowInvitePrompt,
               social.pendingInviteUserID == nil, social.pendingInvite == nil {
                showInviteGoal = true
            }
        }
        .fullScreenCover(isPresented: $showInviteGoal) { InviteGoalView() }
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
