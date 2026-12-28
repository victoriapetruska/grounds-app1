import SwiftUI
import PhotosUI

struct ProfileTabView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var community: CommunityService
    @EnvironmentObject var social: SocialService
    @EnvironmentObject var favorites: FavoritesStore
    @State private var showSubscription = false
    @State private var editBio         = false
    @State private var bioText         = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var avatarImage: UIImage?
    @State private var myCheckIns: [CommunityCheckIn] = []
    @State private var isLoadingActivity = false
    @State private var myPosts: MyPosts?
    @State private var isLoadingPosts = false
    @State private var postsFailed = false
    @State private var activityViewer: PhotoViewerItem?
    // Saved spots open the same ShopDetailView as the map, backed by a view model
    // owned here so it doesn't depend on whatever the map tab has loaded.
    @StateObject private var savedDetailVM = MapViewModel()
    @StateObject private var loc = LocationService()
    @State private var openSavedShop: CoffeeShop?
    @State private var confirmDeleteAccount = false
    @State private var selectedListID: UUID?
    @State private var showStats = false
    @State private var showIconPicker = false
    @State private var showTipJar = false
    @State private var bioError: String?
    @State private var badgeStats: CoffeeStats?
    @State private var showNotificationSettings = false
    @EnvironmentObject var notifications: NotificationManager
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @Environment(\.tabBarHeight) private var tabBarClearance
    @Environment(\.selectTab) private var selectTab
    @Environment(\.tourFocus) private var tourFocus
    @Environment(\.startTour) private var startTour

    /// Nothing to show yet: one welcome card replaces three empty sections.
    private var isBrandNew: Bool {
        !isLoadingActivity && myCheckIns.isEmpty && favorites.favorites.isEmpty
    }

    var user: User { auth.currentUser }

    /// Saved spots, narrowed to the chosen list (Pro), or all of them.
    private var shownSpots: [CoffeeShop] {
        guard let id = selectedListID, favorites.lists.contains(where: { $0.id == id }) else {
            return favorites.favorites
        }
        return favorites.shops(in: id)
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String ?? "1"
        return "Grounds \(v) (\(b))"
    }

    /// Distinct visited shops, most-recent-first, deduped by shopID — this is what
    /// becomes the stamp card. Real data only: no shop appears here without an
    /// actual CheckIn record behind it.
    private var visitedShops: [(shopID: String, shopName: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        for checkIn in myCheckIns where !checkIn.shopID.isEmpty {
            if seen.insert(checkIn.shopID).inserted {
                result.append((checkIn.shopID, checkIn.shopName))
            }
        }
        return result
    }

    private func openSaved(_ shop: CoffeeShop) {
        // enrichShop only updates shops already in the VM's list.
        savedDetailVM.shops = [shop]
        savedDetailVM.selectShop(shop)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { openSavedShop = shop }
    }

    private func deleteAccount() {
        isDeletingAccount = true
        Task {
            do {
                try await AccountDeletion.deleteAccount(userID: user.id, username: user.username)
                notifications.removeAll()
                favorites.removeAll()
                avatarImage = nil
                isDeletingAccount = false
                auth.finishAccountDeletion()
            } catch {
                isDeletingAccount = false
                deleteAccountError = FriendlyError.advice(for: error) + " Some of your data may already be deleted. Try again to finish."
            }
        }
    }

    private func loadAvatarFromDisk() {
        guard avatarImage == nil else { return }
        avatarImage = AvatarStore.load(userID: user.id)
    }

    private func saveAvatar(_ image: UIImage) {
        avatarImage = image
        let id = user.id
        Task { await ProfilePhotos.shared.setMyPhoto(image, userID: id) }
    }

    private func removeAvatar() {
        avatarImage = nil
        let id = user.id
        Task { await ProfilePhotos.shared.removeMyPhoto(userID: id) }
    }

    private func loadActivity() async {
        isLoadingActivity = true
        myCheckIns = await community.fetchCheckIns(forUserID: user.id)
        isLoadingActivity = false
        async let posts: Void = loadPosts()
        badgeStats = try? await community.coffeeStats(userID: user.id)
        await posts
    }

    private func loadPosts() async {
        isLoadingPosts = true
        do {
            myPosts = try await community.myPosts(userID: user.id)
            postsFailed = false
        } catch {
            postsFailed = myPosts == nil
        }
        isLoadingPosts = false
    }

    /// Recent check-ins that have a photo, for tapping through from Recent activity.
    private var activityPhotos: [MyPhoto] {
        myCheckIns.prefix(6).compactMap { c in
            c.photoURL.map { MyPhoto(id: c.id, url: $0, shopID: c.shopID, shopName: c.shopName,
                                     date: c.timestamp, caption: c.caption, fromReview: false) }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                G.parchment.ignoresSafeArea()
                ScrollViewReader { scroller in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 28) {

                        // ── Identity ────────────────────────────────────────────
                        VStack(spacing: 14) {
                            ZStack(alignment: .bottomTrailing) {
                                if let avatarImage {
                                    Image(uiImage: avatarImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 84, height: 84)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(G.stampRed, lineWidth: 2))
                                } else {
                                    ZStack {
                                        Circle().fill(G.kraft)
                                        Text(String(user.name.prefix(1)).uppercased())
                                            .font(G.serif(30, weight: .bold))
                                            .foregroundStyle(G.darkRoast)
                                    }
                                    .frame(width: 84, height: 84)
                                    .overlay(Circle().stroke(G.stampRed, lineWidth: 2))
                                }
                                Menu {
                                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                        Label(avatarImage == nil ? "Choose photo" : "Change photo",
                                              systemImage: "photo.on.rectangle")
                                    }
                                    if avatarImage != nil {
                                        Button("Remove photo", systemImage: "trash", role: .destructive) {
                                            removeAvatar()
                                        }
                                    }
                                } label: {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(G.parchment)
                                        .padding(6)
                                        .background(G.darkRoast)
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel("Profile photo")
                            }

                            VStack(spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(user.name)
                                        .font(G.serif(22, weight: .bold))
                                        .foregroundStyle(G.darkRoast)
                                    if user.isPremium { PaperProBadge() }
                                }
                                if !user.username.isEmpty {
                                    Text("@\(user.username)")
                                        .font(G.mono(13))
                                        .foregroundStyle(G.lightRoast)
                                }
                                if social.isFoundingMember {
                                    FoundingMemberBadge().padding(.top, 2)
                                }

                                if editBio {
                                    HStack(spacing: 8) {
                                        TextField("Add a bio…", text: $bioText)
                                            .font(G.sans(14))
                                            .padding(.horizontal, 12).padding(.vertical, 8)
                                            .background(G.kraft)
                                            .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
                                        Button {
                                            guard ContentFilter.isClean(bioText) else {
                                                bioError = ContentFilter.bioMessage
                                                return
                                            }
                                            bioError = nil
                                            auth.updateBio(bioText)
                                            editBio = false
                                            Task {
                                                await social.upsertProfile(
                                                    userID: user.id, username: user.username,
                                                    name: user.name, bio: bioText
                                                )
                                            }
                                        } label: {
                                            Text("Save").font(G.sans(13, weight: .semibold)).foregroundStyle(G.stampRed)
                                        }
                                    }
                                    .padding(.horizontal, 30)
                                    .padding(.top, 4)
                                    if let bioError {
                                        Text(bioError)
                                            .font(G.sans(12))
                                            .foregroundStyle(G.stampRed)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 30)
                                    }
                                } else {
                                    Button {
                                        bioError = nil
                                        bioText = user.bio
                                        editBio = true
                                    } label: {
                                        Text(user.bio.isEmpty ? "Add a bio…" : user.bio)
                                            .font(G.sans(14))
                                            .foregroundStyle(user.bio.isEmpty ? G.lightRoast : G.darkRoast.opacity(0.8))
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 30)
                                    }
                                }
                            }
                        }
                        .padding(.top, 16)

                        if isBrandNew {
                            ProfileWelcomeCard { selectTab(0) }
                                .tourAnchor("profile.stamps")
                                .id("profile.stamps")
                                .padding(.horizontal, 20)
                        }

                        // ── Recent activity ──────────────────────────────────────
                        if isLoadingActivity && myCheckIns.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                PaperSectionHeader("Recent activity")
                                VStack(spacing: 8) {
                                    ForEach(0..<3, id: \.self) { _ in SkeletonRow(thumbnail: 44, lines: 2) }
                                }
                            }
                            .padding(.horizontal, 20)
                        } else if !myCheckIns.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                PaperSectionHeader("Recent activity")
                                VStack(spacing: 8) {
                                    ForEach(myCheckIns.prefix(6)) { checkIn in
                                        if let i = activityPhotos.firstIndex(where: { $0.id == checkIn.id }) {
                                            Button { activityViewer = PhotoViewerItem(photos: activityPhotos, start: i) } label: {
                                                ActivityRow(checkIn: checkIn)
                                            }
                                            .buttonStyle(.pressable)
                                        } else {
                                            ActivityRow(checkIn: checkIn)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }

                        // ── Check-ins still uploading ──────────────────────────────
                        if community.pendingUploads > 0 {
                            Button { Task { await community.uploadPendingCheckIns() } } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "icloud.and.arrow.up")
                                        .foregroundStyle(G.stampRed)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(community.pendingUploads == 1 ? "1 check-in waiting to upload"
                                             : "\(community.pendingUploads) check-ins waiting to upload")
                                            .font(G.sans(14, weight: .semibold))
                                            .foregroundStyle(G.darkRoast)
                                        Text("Saved on this phone. Tap to try now.")
                                            .font(G.sans(12))
                                            .foregroundStyle(G.lightRoast)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(G.kraft)
                                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                            }
                            .buttonStyle(.pressable)
                            .padding(.horizontal, 20)
                        }

                        // ── Your photos and reviews ─────────────────────────────────
                        YourPostsSection(posts: myPosts, isLoading: isLoadingPosts, failed: postsFailed && !myCheckIns.isEmpty) {
                            Task { await loadPosts() }
                        }
                        .padding(.horizontal, 20)

                        // ── Stamp card ────────────────────────────────────────────
                        if !visitedShops.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                PaperSectionHeader("Stamp card",
                                                   subtitle: visitedShops.count == 1 ? "1 shop" : "\(visitedShops.count) shops")
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 14)], spacing: 16) {
                                    ForEach(visitedShops, id: \.shopID) { shop in
                                        VStack(spacing: 6) {
                                            StampMark(
                                                symbol: String(shop.shopName.prefix(1)).uppercased(),
                                                // Stable per shop, so stamps don't re-tilt on every redraw.
                                                rotation: Double(abs(shop.shopID.hashValue) % 25) - 12
                                            )
                                            Text(shop.shopName)
                                                .font(G.sans(11))
                                                .foregroundStyle(G.lightRoast)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                            .tourAnchor("profile.stamps")
                            .id("profile.stamps")
                            .padding(.horizontal, 20)
                        }

                        // ── Badges ────────────────────────────────────────────────
                        BadgesSection(stats: badgeStats, friends: social.friends.count,
                                      invitesSent: social.invitesSentCount)
                            .tourAnchor("profile.badges")
                            .id("profile.badges")
                            .padding(.horizontal, 20)

                        // ── Coffee stats (Pro) ──────────────────────────────────
                        if !myCheckIns.isEmpty {
                            CoffeeStatsCard(isPremium: user.isPremium) {
                                if user.isPremium { showStats = true } else { showSubscription = true }
                            }
                            .padding(.horizontal, 20)
                        }

                        // ── Saved spots (with Pro lists) ──────────────────────────
                        if !favorites.favorites.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                PaperSectionHeader("Saved spots", subtitle: "\(shownSpots.count) saved")
                                SpotListChips(selection: $selectedListID, isPremium: user.isPremium) {
                                    showSubscription = true
                                }
                                VStack(spacing: 8) {
                                    if shownSpots.isEmpty {
                                        Text("Nothing in this list yet. Open a shop and tap the list button next to the heart.")
                                            .font(G.sans(13))
                                            .foregroundStyle(G.lightRoast)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.vertical, 8)
                                    }
                                    ForEach(shownSpots) { shop in
                                        SavedSpotRow(shop: shop) {
                                            favorites.remove(shop.id)
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture { openSaved(shop) }
                                    }
                                    HStack {
                                        Spacer()
                                        GoogleMapsAttribution()
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }

                        // ── Pro upsell ────────────────────────────────────────────
                        if !user.isPremium {
                            PaperProUpsellBanner { showSubscription = true }
                                .padding(.horizontal, 20)
                        }

                        // ── Settings: every row does something real ──────────────
                        VStack(spacing: 1) {
                            Button {
                                if user.isPremium { showIconPicker = true } else { showSubscription = true }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "app.badge.fill").foregroundStyle(G.stampRed).frame(width: 22)
                                    Text("App icon").font(G.sans(15)).foregroundStyle(G.darkRoast)
                                    Spacer()
                                    Image(systemName: user.isPremium ? "chevron.right" : "crown.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(user.isPremium ? G.lightRoast : G.stampRed)
                                }
                                .padding(16)
                                .background(G.kraft)
                            }
                            .buttonStyle(.pressable)
                            Button { showTipJar = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "cup.and.saucer.fill").foregroundStyle(G.stampRed).frame(width: 22)
                                    Text("Tip jar").font(G.sans(15)).foregroundStyle(G.darkRoast)
                                    Spacer()
                                    Text("Buy me a coffee").font(G.sans(13)).foregroundStyle(G.lightRoast)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(G.lightRoast)
                                }
                                .padding(16)
                                .background(G.kraft)
                            }
                            .buttonStyle(.pressable)
                            Button { showNotificationSettings = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "bell.fill").foregroundStyle(G.stampRed).frame(width: 22)
                                    Text("Notifications").font(G.sans(15)).foregroundStyle(G.darkRoast)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(G.lightRoast)
                                }
                                .padding(16)
                                .background(G.kraft)
                            }
                            .buttonStyle(.pressable)
                            Button(action: startTour) {
                                HStack(spacing: 12) {
                                    Image(systemName: "sparkles").foregroundStyle(G.stampRed).frame(width: 22)
                                    Text("Take the tour again").font(G.sans(15)).foregroundStyle(G.darkRoast)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(G.lightRoast)
                                }
                                .padding(16)
                                .background(G.kraft)
                            }
                            .buttonStyle(.pressable)
                            PaperLinkRow(icon: "questionmark.circle.fill", label: "Help & feedback",
                                         url: "https://joingrounds.app/support.html")
                            PaperLinkRow(icon: "hand.raised.fill", label: "Privacy policy",
                                         url: "https://joingrounds.app/privacy-policy.html")
                            PaperLinkRow(icon: "doc.text.fill", label: "Terms of use",
                                         url: "https://joingrounds.app/terms.html")
                            Button {
                                auth.signOut()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "rectangle.portrait.and.arrow.right")
                                        .foregroundStyle(G.stampRed).frame(width: 22)
                                    Text("Sign out").font(G.sans(15)).foregroundStyle(G.stampRed)
                                    Spacer()
                                }
                                .padding(16)
                                .background(G.kraft)
                            }
                            .buttonStyle(.pressable)
                        }
                        .background(G.parchment)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        .padding(.horizontal, 20)

                        Button("Delete account", role: .destructive) { confirmDeleteAccount = true }
                            .font(G.sans(15))
                            .foregroundStyle(G.stampRed)
                            .disabled(isDeletingAccount)

                        Text(appVersion)
                            .font(G.sans(12))
                            .foregroundStyle(G.lightRoast)

                        Color.clear.frame(height: 80)
                    }
                }
                // The tour spotlights sections further down; bring them on screen.
                .task(id: tourFocus) {
                    guard let focus = tourFocus, focus.hasPrefix("profile.") else { return }
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation(.easeInOut(duration: 0.35)) { scroller.scrollTo(focus, anchor: UnitPoint(x: 0.5, y: 0.78)) }
                }
                }
            }
            .sheet(isPresented: $showSubscription) { SubscriptionView() }
            .sheet(isPresented: $showStats) { CoffeeStatsView(userID: user.id) }
            .sheet(isPresented: $showIconPicker) { AppIconPicker().presentationDetents([.medium]) }
            .sheet(isPresented: $showNotificationSettings) { NotificationSettingsView() }
            .sheet(isPresented: $showTipJar) { TipJarView().presentationDetents([.medium, .large]) }
            .confirmationDialog("Delete your Grounds account?", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) { deleteAccount() }
            } message: {
                Text("This permanently deletes your profile, check-ins and photos, reviews, Coffee Bar notes, friend requests and battles. It can't be undone. To also stop using Sign in with Apple for Grounds, go to Settings › your name › Sign-In & Security.")
            }
            .alert("Couldn't delete your account", isPresented: Binding(
                get: { deleteAccountError != nil },
                set: { if !$0 { deleteAccountError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteAccountError ?? "")
            }
            .overlay {
                if isDeletingAccount {
                    ZStack {
                        G.parchment.opacity(0.85).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView().tint(G.darkRoast)
                            Text("Deleting your account…").font(G.sans(15)).foregroundStyle(G.darkRoast)
                        }
                    }
                }
            }
        }
        .overlay {
            // Same inline, non-draggable shop page as the map tab.
            if let shop = openSavedShop {
                ShopDetailView(initialShop: shop, vm: savedDetailVM, userLocation: loc.location) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.92)) { openSavedShop = nil }
                }
                .padding(.bottom, tabBarClearance)
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom))
            }
        }
        .onAppear { loadAvatarFromDisk() }
        .task(id: user.id) { await loadActivity() }   // reloads if the account changes
        // New check-ins (including queued ones that just uploaded) refresh your posts.
        .onChange(of: community.recentCheckIns.first?.id) { _, _ in Task { await loadActivity() } }
        .fullScreenCover(item: $activityViewer) { MyPhotoViewer(photos: $0.photos, startIndex: $0.start) }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    saveAvatar(image)
                }
            }
        }
    }
}

// MARK: - Sub-views (paper palette)

struct PaperProBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "crown.fill").font(.system(size: 8))
            Text("PRO").font(G.mono(9))
        }
        .foregroundStyle(G.parchment)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(G.stampRed)
        .clipShape(Capsule())
    }
}

struct PaperSectionHeader: View {
    let title: String
    var subtitle: String = ""
    init(_ title: String, subtitle: String = "") { self.title = title; self.subtitle = subtitle }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(G.serif(20, weight: .semibold))
                .foregroundStyle(G.darkRoast)
                .lineLimit(1)
                .layoutPriority(1)   // the heading wins; the subtitle truncates first
            Spacer(minLength: G.Space.m)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(G.sans(13))
                    .foregroundStyle(G.lightRoast)
                    .lineLimit(1)
            }
        }
    }
}

struct PaperEmptyRow: View {
    let text: String
    var body: some View {
        Text(text)
            .font(G.sans(13))
            .foregroundStyle(G.lightRoast)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

struct ActivityRow: View {
    let checkIn: CommunityCheckIn
    var body: some View {
        HStack(spacing: 12) {
            if let url = checkIn.photoURL {
                CachedAsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Color(G.kraftLine)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: G.Radius.small).fill(G.kraft)
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(G.lightRoast)
                }
                .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(checkIn.shopName)
                    .font(G.sans(14, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
                if let caption = checkIn.caption, !caption.isEmpty {
                    Text(caption)
                        .font(G.sans(12))
                        .foregroundStyle(G.lightRoast)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text(checkIn.timestamp.formatted(.relative(presentation: .named)))
                .font(G.mono(10))
                .foregroundStyle(G.lightRoast)
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

struct SavedSpotRow: View {
    let shop: CoffeeShop
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ShopThumbnail(urlString: shop.photos.first, size: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(shop.name)
                    .font(G.sans(14, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
                    .lineLimit(1)
                RatingPriceLabel(shop: shop, fontSize: 11)
                Text(shop.address)
                    .font(G.sans(11))
                    .foregroundStyle(G.lightRoast)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onRemove) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(G.stampRed)
                    .padding(8)
            }
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

/// A settings row that opens a real page, never a dead end.
struct PaperLinkRow: View {
    let icon: String
    let label: String
    let url: String
    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(G.stampRed).frame(width: 22)
                Text(label).font(G.sans(15)).foregroundStyle(G.darkRoast)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(G.lightRoast)
            }
            .padding(16)
            .background(G.kraft)
        }
        .buttonStyle(.pressable)
    }
}

/// First-run Profile: one friendly card with a next step, instead of stacked empty boxes.
struct ProfileWelcomeCard: View {
    let onFindCoffee: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            StampMark(symbol: "cup.and.saucer.fill", isSymbolName: true, size: 64)
                .opacity(0.85)
            VStack(spacing: 6) {
                Text("Your stamp card starts here")
                    .font(G.serif(20, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
                Text("Check in at a coffee shop to earn your first stamp. Tap the heart on any shop to save it for later.")
                    .font(G.sans(15))
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)
            }
            GButton("Find coffee nearby", icon: "map.fill", action: onFindCoffee)
                .padding(.top, 4)
        }
        .padding(G.Space.xl)
        .frame(maxWidth: .infinity)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.large))
    }
}

struct PaperProUpsellBanner: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(G.darkRoast).frame(width: 46, height: 46)
                    Image(systemName: "crown.fill").font(.system(size: 18)).foregroundStyle(G.parchment)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Upgrade to Grounds Pro")
                        .font(G.sans(14, weight: .semibold))
                        .foregroundStyle(G.darkRoast)
                    Text("Every shop photo, review photos, lists, stats and app icons")
                        .font(G.sans(13))
                        .foregroundStyle(G.lightRoast)
                }
                // Button labels center wrapped text by default.
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(G.lightRoast)
            }
            .padding(14)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        }
        .buttonStyle(.plain)
    }
}
