import SwiftUI
import MapKit
import CoreLocation
import PhotosUI

struct ShopDetailView: View {
    let initialShop: CoffeeShop
    @ObservedObject var vm: MapViewModel
    let userLocation: CLLocation?
    /// When set, the page is shown inline inside a tab (not as a sheet) and the X
    /// calls this instead of dismiss().
    var onClose: (() -> Void)? = nil

    /// Tracks vm.selectedShop live so async enrichment (fuller photo set, hours, phone)
    /// reaches the already-presented sheet instead of being stuck on the initial snapshot.
    private var shop: CoffeeShop {
        vm.selectedShop?.id == initialShop.id ? (vm.selectedShop ?? initialShop) : initialShop
    }
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var community: CommunityService
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var promos: ShopPromoService
    @State private var ownerProfile: OwnerShopProfile?
    @State private var offerToShow: ShopOffer?
    @Environment(\.dismiss) var dismiss
    @State private var selectedTab = 0
    @State private var showCheckIn = false
    @State private var showWriteReview = false
    @State private var showSubscription = false
    @State private var didCheckIn = false
    @State private var checkInBlockedMessage: String?
    @State private var realCheckInCount = 0
    @State private var photoViewerStart: PhotoViewerStart?
    @State private var heroIndex = 0
    @State private var coffeeBarReports: [CoffeeBarReport] = []
    @State private var showEditCoffeeBar = false
    @State private var groundsReviews: [Review] = [] {
        didSet {
            let ids = groundsReviews.map(\.userID)
            Task { await ProfilePhotos.shared.refresh(userIDs: ids) }
        }
    }
    @State private var hasCheckedInHere = false
    @State private var showNeedsCheckIn = false
    /// People whose reviews this person chose to hide (Apple's "block" requirement
    /// for user-posted content). Stored on-device as comma-separated user IDs.
    @AppStorage("hiddenReviewerIDs") private var hiddenReviewerIDs = ""

    private var coffeeBarSummary: CoffeeBarSummary {
        CoffeeBarSummary(reports: coffeeBarReports, reviewTexts: (groundsReviews + reviews).map(\.body))
    }
    private var myCoffeeBarReport: CoffeeBarReport {
        coffeeBarReports.first { $0.userID == auth.currentUser.id }
            ?? CoffeeBarReport(shopID: shop.id, userID: auth.currentUser.id)
    }

    /// True when there are photos beyond the free limit, so the carousel ends with a
    /// "See all photos with Pro" card.
    private var hasLockedPhotos: Bool { viewablePhotos.count < shop.photos.count }

    // Pull-to-close (inline page only): overscrolling past the top by this much and
    // letting go closes the page. Shorter pulls just rubber-band back as usual.
    // 150 (not lower) so a casual scroll-to-top flick can't close it by accident.
    private static let pullToCloseThreshold: CGFloat = 150
    @State private var pullDistance: CGFloat = 0
    @State private var pullArmed = false
    @State private var closeOffset: CGFloat = 0

    private func closeByPull() {
        withAnimation(.easeIn(duration: 0.22)) {
            closeOffset = 1000
        } completion: {
            onClose?()
        }
    }

    private var isEmbedded: Bool { onClose != nil }
    /// Free users can view the first 3 photos, matching the Photos tab's Pro lock.
    private var viewablePhotos: [String] {
        auth.currentUser.isPremium ? shop.photos : Array(shop.photos.prefix(3))
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    /// Must be within this distance of the shop to check in — prevents faking a visit for leaderboard points.
    static let maxCheckInDistanceMeters: CLLocationDistance = 150

    /// Google's reviews for this shop.
    var reviews: [Review] { vm.currentShopReviews }

    /// Checked in here at some point (CloudKit) or just now in this session. This is
    /// what unlocks writing a review and adding Coffee Bar details.
    var hasVisited: Bool { hasCheckedInHere || didCheckIn }

    private var hiddenReviewers: Set<String> {
        Set(hiddenReviewerIDs.split(separator: ",").map(String.init))
    }
    private var visibleGroundsReviews: [Review] {
        groundsReviews.filter { !hiddenReviewers.contains($0.userID) }
    }
    private var myReview: Review? {
        groundsReviews.first { $0.userID == auth.currentUser.id }
    }

    private func loadRealData() async {
        async let count = community.checkInCount(forShopID: shop.id)
        async let reports = community.coffeeBarReports(forShopID: shop.id)
        async let mine = community.hasCheckedIn(userID: auth.currentUser.id, shopID: shop.id)
        async let written = community.reviews(forShopID: shop.id)
        realCheckInCount = await count
        coffeeBarReports = await reports
        hasCheckedInHere = await mine
        groundsReviews = await written
    }

    private func hideReviews(from userID: String) {
        var ids = hiddenReviewers
        ids.insert(userID)
        hiddenReviewerIDs = ids.sorted().joined(separator: ",")
    }

    /// Opens a pre-filled email to the support address listed on joingrounds.app.
    private func report(_ review: Review) {
        let subject = "Report a review on \(shop.name)"
        let body = "Review ID: \(review.id)\nWhat's wrong with it:\n"
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = SupportConfig.email
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        if let url = c.url { UIApplication.shared.open(url) }
    }

    private func attemptCheckIn() {
        guard let userLocation else {
            checkInBlockedMessage = "Turn on Location Services to check in here."
            return
        }
        let shopLocation = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
        let distance = userLocation.distance(from: shopLocation)
        guard distance <= Self.maxCheckInDistanceMeters else {
            checkInBlockedMessage = "You need to be at \(shop.name) to check in. Get closer and try again."
            return
        }
        vm.checkIn(to: shop)
        didCheckIn = true
        showCheckIn = true
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {

                    // ── Hero photo ────────────────────────────────────────────
                    ZStack(alignment: .topLeading) {
                        heroPhoto

                        // Close + favorite
                        HStack {
                            Button { close() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(G.darkRoast)
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            Spacer()
                            AddToListButton(shop: shop, isPremium: auth.currentUser.isPremium) {
                                showSubscription = true
                            }
                            Button {
                                favorites.toggle(shop)
                            } label: {
                                Image(systemName: favorites.isFavorited(shop.id) ? "heart.fill" : "heart")
                                    .font(.system(size: 16))
                                    .foregroundStyle(favorites.isFavorited(shop.id) ? G.stampRed : G.darkRoast)
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .buttonStyle(PressableStyle(scale: 0.88))
                            .sensoryFeedback(trigger: favorites.isFavorited(shop.id)) { _, saved in
                                saved ? .impact(weight: .medium) : .impact(weight: .light)
                            }
                        }
                        .padding(16)
                        .padding(.top, 44)
                    }

                    // ── Info ──────────────────────────────────────────────────
                    VStack(alignment: .leading, spacing: 16) {

                        // Name + rating
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(shop.name)
                                    .font(G.serif(23, weight: .bold))
                                    .foregroundStyle(G.darkRoast)
                                HStack(spacing: 6) {
                                    if let rating = shop.rating {
                                        StarRow(rating: rating)
                                        Text("(\(shop.reviewCount))")
                                            .font(G.mono(12))
                                            .foregroundStyle(G.lightRoast)
                                    } else {
                                        Text("No rating yet")
                                            .font(G.mono(12))
                                            .foregroundStyle(G.lightRoast)
                                    }
                                }
                                GoogleMapsAttribution()
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                if let price = shop.priceString {
                                    Text(price)
                                        .font(G.serif(17, weight: .bold))
                                        .foregroundStyle(G.darkRoast)
                                }
                                Text(shop.isOpenNow ? "Open Now" : "Closed")
                                    .font(G.sans(12, weight: .medium))
                                    .foregroundStyle(shop.isOpenNow ? G.sage : G.stampRed)
                            }
                        }

                        // Tags (real ones only — often none)
                        if !shop.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(shop.tags, id: \.self) { tag in
                                        TagChip(label: tag.capitalized,
                                                icon: iconFor(tag: tag))
                                    }
                                }
                            }
                        }

                        // Quick stats
                        HStack(spacing: 0) {
                            StatPill(value: "\(realCheckInCount)", label: "Check-ins", icon: "mappin.circle.fill")
                            Divider().frame(height: 32).background(G.kraftLine)
                            StatPill(value: "\(shop.reviewCount)", label: "Reviews", icon: "star.fill")
                            Divider().frame(height: 32).background(G.kraftLine)
                            StatPill(value: shop.todayHours, label: "Today", icon: "clock.fill")
                        }
                        .background(G.kraft)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))

                        // Address
                        HStack(spacing: 10) {
                            Image(systemName: "mappin.fill")
                                .foregroundStyle(G.stampRed)
                            Text(shop.address)
                                .font(G.sans(14))
                                .foregroundStyle(G.darkRoast.opacity(0.8))
                        }

                        // Offers and story from the shop's verified owner (Grounds for Shops).
                        ForEach(promos.liveOffers(for: shop.id)) { offer in
                            ShopOfferCard(offer: offer) { offerToShow = offer }
                        }
                        if let ownerProfile {
                            OwnerStoryCard(profile: ownerProfile)
                        }

                        // Coffee Bar — only when there's something to show, or
                        // when this user has visited and can add details.
                        if !coffeeBarSummary.isEmpty || hasVisited {
                            CoffeeBarCard(summary: coffeeBarSummary, canEdit: hasVisited) {
                                showEditCoffeeBar = true
                            }
                        }

                        // Action buttons
                        HStack(spacing: 10) {
                            GButton("Directions", icon: "arrow.triangle.turn.up.right.diamond.fill",
                                    style: .outline) {
                                openDirections()
                            }
                            GButton(didCheckIn ? "Checked in" : "Check in",
                                    icon: didCheckIn ? "checkmark" : "mappin.and.ellipse",
                                    style: didCheckIn ? .ghost : .gold) {
                                if !didCheckIn { attemptCheckIn() }
                            }
                            .sensoryFeedback(.success, trigger: didCheckIn) { _, done in done }
                            .sensoryFeedback(.warning, trigger: checkInBlockedMessage) { _, msg in msg != nil }
                        }

                        // ── Tabs ──────────────────────────────────────────────
                        Picker("", selection: $selectedTab) {
                            Text("Reviews").tag(0)
                            Text("Photos").tag(1)
                            Text("Info").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .padding(.vertical, 4)

                        // Tab content
                        Group {
                            switch selectedTab {
                            case 0: ReviewsTab(
                                        groundsReviews: visibleGroundsReviews,
                                        googleReviews: reviews,
                                        myUserID: auth.currentUser.id,
                                        onReport: report,
                                        onHide: { hideReviews(from: $0.userID) }
                                    )
                            case 1: PhotosTab(shop: shop, onPro: { showSubscription = true }, isPremium: auth.currentUser.isPremium,
                                               onOpenPhoto: { photoViewerStart = PhotoViewerStart(index: $0) })
                            default: InfoTab(shop: shop)
                            }
                        }
                    }
                    .padding(20)
                    .background(G.parchment)
                }
                // The page's paper background travels with the content (and extends far
                // below it so bottom overscroll never shows a gap). Inline, the scroll
                // view itself is clear, so pulling down at the top slides the whole page
                // down and reveals the live map / tab behind it, like lifting a card.
                .background(alignment: .top) {
                    G.parchment.padding(.bottom, -2000)
                }
            }
            .background(isEmbedded ? Color.clear : G.parchment)
            .ignoresSafeArea(edges: .top)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                -(geo.contentOffset.y + geo.contentInsets.top)
            } action: { _, overscroll in
                guard isEmbedded else { return }
                pullDistance = max(0, overscroll)
                let armed = pullDistance >= Self.pullToCloseThreshold
                if armed != pullArmed { pullArmed = armed }
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                // Finger lifted while past the threshold → close.
                if isEmbedded, oldPhase == .interacting, newPhase != .interacting, pullArmed {
                    closeByPull()
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: pullArmed) { _, armed in armed }

            // ── Pull-to-close hint ────────────────────────────────────────────
            if isEmbedded && pullDistance > 8 {
                VStack {
                    Label(pullArmed ? "Release to close" : "Pull to close",
                          systemImage: pullArmed ? "xmark" : "chevron.down")
                        .font(G.sans(12, weight: .semibold))
                        .foregroundStyle(pullArmed ? G.parchment : G.darkRoast)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(pullArmed ? G.stampRed : G.kraft, in: Capsule())
                        .overlay(Capsule().stroke(G.kraftLine, lineWidth: pullArmed ? 0 : 1))
                        .opacity(min(1, pullDistance / Self.pullToCloseThreshold))
                        .animation(.easeOut(duration: 0.15), value: pullArmed)
                        .padding(.top, 6)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            // ── Write review button ───────────────────────────────────────────
            if selectedTab == 0 {
                Button {
                    if hasVisited { showWriteReview = true } else { showNeedsCheckIn = true }
                } label: {
                    Label(myReview == nil ? "Write a review" : "Edit your review", systemImage: "pencil")
                        .font(G.sans(15, weight: .semibold))
                        .foregroundStyle(G.parchment)
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .background(G.stampRed)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        .padding(.horizontal, 20)
                        // Inline above the tab bar there's no home indicator to clear.
                        .padding(.bottom, isEmbedded ? 14 : 34)
                        .background(G.parchment.opacity(0.95))
                }
                // Moves down with the page while pulling to close, instead of staying
                // pinned at the bottom over the revealed map.
                .offset(y: pullDistance)
            }
        }
        .offset(y: closeOffset)
        .task(id: shop.id) { await loadRealData() }
        .task(id: shop.id) {
            ownerProfile = nil
            async let offers: Void = promos.refresh(placeIDs: [shop.id])
            ownerProfile = await promos.profile(for: shop.id)
            await offers
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "debugShowOffer") {
                offerToShow = promos.liveOffers(for: shop.id).first
            }
            // Screenshots: -debugOpenPhoto YES opens the first shop photo.
            if UserDefaults.standard.bool(forKey: "debugOpenPhoto") {
                try? await Task.sleep(for: .seconds(2))
                photoViewerStart = PhotoViewerStart(index: 0)
            }
            #endif
        }
        .fullScreenCover(item: $offerToShow) { offer in
            OfferRedeemView(offer: offer, shopName: shop.name)
        }
        .onChange(of: shop) { _, s in favorites.updateIfSaved(s) }
        .sheet(isPresented: $showWriteReview, onDismiss: {
            Task { groundsReviews = await community.reviews(forShopID: shop.id) }
        }) {
            WriteReviewView(
                shop: shop,
                existing: myReview,
                onSave: { await community.saveReview($0, newPhotos: $1) },
                onDelete: { await community.deleteReview(shopID: shop.id, userID: auth.currentUser.id) }
            )
        }
        .alert("Check in here first", isPresented: $showNeedsCheckIn) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Reviews on Grounds come from people who've been there. Check in at \(shop.name) on your next visit to write one.")
        }
        .sheet(isPresented: $showEditCoffeeBar) {
            EditCoffeeBarView(shopName: shop.name, report: myCoffeeBarReport) { report in
                let ok = await community.saveCoffeeBarReport(report)
                if ok { coffeeBarReports = await community.coffeeBarReports(forShopID: shop.id) }
                return ok
            }
        }
        .fullScreenCover(item: $photoViewerStart) { start in
            PhotoViewer(photos: viewablePhotos, startIndex: start.index)
        }
        .sheet(isPresented: $showSubscription) {
            SubscriptionView()
        }
        .sheet(isPresented: $showCheckIn) {
            CheckInConfirmView(shop: shop)
        }
        .alert("Can't check in yet", isPresented: Binding(
            get: { checkInBlockedMessage != nil },
            set: { if !$0 { checkInBlockedMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(checkInBlockedMessage ?? "")
        }
    }

    func openDirections() {
        let mapItem = shop.mapItem
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    func iconFor(tag: String) -> String? {
        let map = ["wifi":"wifi","dog-friendly":"pawprint.fill","outdoor":"leaf.fill",
                   "specialty":"flask.fill","pour-over":"drop.fill","cold-brew":"snowflake",
                   "espresso":"bolt.fill","cozy":"house.fill"]
        return map[tag]
    }

    /// Swipeable photo carousel. Tap a photo to open it full screen.
    @ViewBuilder
    private var heroPhoto: some View {
        if viewablePhotos.isEmpty {
            heroPlaceholder
        } else {
            let pageCount = viewablePhotos.count + (hasLockedPhotos ? 1 : 0)
            TabView(selection: $heroIndex) {
                ForEach(viewablePhotos.indices, id: \.self) { i in
                    CachedAsyncImage(url: URL(string: viewablePhotos[i]),
                               transaction: Transaction(animation: .easeOut(duration: 0.3))) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable().scaledToFill().transition(.opacity)
                        case .empty:
                            G.kraft.frame(height: 240).shimmering()
                        default:
                            heroPlaceholder
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 240)
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture { photoViewerStart = PhotoViewerStart(index: i) }
                    .tag(i)
                }

                if hasLockedPhotos {
                    Button { showSubscription = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "lock.fill").font(.system(size: 26))
                            Text("See all \(shop.photos.count) photos with Pro")
                                .font(G.sans(14, weight: .semibold))
                        }
                        .foregroundStyle(G.parchment)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(G.darkRoast)
                    }
                    .frame(height: 240)
                    .tag(viewablePhotos.count)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: pageCount > 1 ? .always : .never))
            .frame(height: 240)
            .overlay(alignment: .bottomTrailing) {
                if heroIndex < viewablePhotos.count {
                    Label("\(heroIndex + 1) / \(viewablePhotos.count)", systemImage: "photo.on.rectangle")
                        .font(G.mono(11))
                        .foregroundStyle(G.darkRoast)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.horizontal, 12)
                        .padding(.bottom, 28)   // clear of the page dots
                        .allowsHitTesting(false)
                }
            }
            // Photos arrive in a fuller set after details load; keep the index valid.
            .onChange(of: viewablePhotos.count) { _, count in
                if heroIndex >= count + (hasLockedPhotos ? 1 : 0) { heroIndex = 0 }
            }
        }
    }

    private var heroPlaceholder: some View {
        Rectangle()
            .fill(G.kraft)
            .frame(height: 240)
            .overlay(
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 60))
                    .foregroundStyle(G.lightRoast)
            )
    }
}

// MARK: - Sub-views
struct StatPill: View {
    let value: String; let label: String; let icon: String
    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(G.stampRed)
            Text(value).font(G.mono(12)).foregroundStyle(G.darkRoast).lineLimit(1)
            Text(label).font(G.sans(10, weight: .medium)).foregroundStyle(G.lightRoast)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
}

struct ReviewsTab: View {
    let groundsReviews: [Review]
    let googleReviews: [Review]
    let myUserID: String
    let onReport: (Review) -> Void
    let onHide: (Review) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if groundsReviews.isEmpty && googleReviews.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No reviews yet").font(G.serif(20, weight: .semibold)).foregroundStyle(G.darkRoast)
                    Text("Check in here and you can write the first one.")
                        .font(G.sans(15)).foregroundStyle(G.lightRoast)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 24)
            }

            if !groundsReviews.isEmpty {
                Text("From Grounds visitors")
                    .font(G.serif(17, weight: .semibold)).foregroundStyle(G.darkRoast)
                ForEach(groundsReviews) { review in
                    ReviewCard(review: review,
                               isMine: review.userID == myUserID,
                               onReport: { onReport(review) },
                               onHide: { onHide(review) })
                }
            }

            if !googleReviews.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text("Google reviews")
                        .font(G.serif(17, weight: .semibold)).foregroundStyle(G.darkRoast)
                    Spacer()
                    GoogleMapsAttribution()
                }
                .padding(.top, groundsReviews.isEmpty ? 0 : 12)
                ForEach(googleReviews) { review in ReviewCard(review: review) }
            }
        }
    }
}

struct ReviewCard: View {
    let review: Review
    var isMine = false
    var onReport: (() -> Void)? = nil
    var onHide: (() -> Void)? = nil
    @State private var viewerStart: PhotoViewerStart?

    var body: some View {
        PaperCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    if review.isFromGrounds {
                        UserAvatar(userID: review.userID, name: review.userName, size: 36)
                    } else {
                        AvatarView(name: review.userName, size: 36)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(isMine ? "You" : review.userName)
                                .font(G.sans(14, weight: .semibold)).foregroundStyle(G.darkRoast)
                            if review.isFromGrounds {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 11)).foregroundStyle(G.sage)
                                    .accessibilityLabel("Checked in here")
                            }
                        }
                        Text(review.isFromGrounds ? "Checked in · \(review.timeAgo)" : review.timeAgo)
                            .font(G.sans(12)).foregroundStyle(G.lightRoast)
                    }
                    Spacer()
                    StarRow(rating: review.rating, size: 11)
                    if review.isFromGrounds && !isMine, let onReport, let onHide {
                        Menu {
                            Button("Report review", systemImage: "flag", action: onReport)
                            Button("Hide reviews from this person", systemImage: "eye.slash", role: .destructive, action: onHide)
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(G.lightRoast)
                                .frame(width: 28, height: 24)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("More options")
                    }
                }
                if !review.title.isEmpty {
                    Text(review.title).font(G.sans(15, weight: .semibold)).foregroundStyle(G.darkRoast)
                }
                Text(review.body).font(G.sans(15)).foregroundStyle(G.darkRoast.opacity(0.85)).lineLimit(6)
                if !review.photoURLs.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(review.photoURLs.indices, id: \.self) { i in
                            CachedAsyncImage(url: URL(string: review.photoURLs[i])) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    G.kraftLine.opacity(0.5)
                                }
                            }
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
                            .contentShape(Rectangle())
                            .onTapGesture { viewerStart = PhotoViewerStart(index: i) }
                        }
                    }
                    .accessibilityLabel(review.photoURLs.count == 1 ? "1 photo" : "\(review.photoURLs.count) photos")
                }
                if let drink = review.drink {
                    Label("Had a \(drink.lowercased())", systemImage: "cup.and.saucer.fill")
                        .font(G.sans(12, weight: .medium))
                        .foregroundStyle(G.lightRoast)
                }
            }
        }
        .fullScreenCover(item: $viewerStart) { start in
            PhotoViewer(photos: review.photoURLs, startIndex: start.index, isFromGoogle: false)
        }
    }
}

struct PhotosTab: View {
    let shop: CoffeeShop
    let onPro: () -> Void
    let isPremium: Bool
    var onOpenPhoto: (Int) -> Void = { _ in }
    let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(0..<max(6, shop.photos.count), id: \.self) { i in
                    ZStack {
                        if i < shop.photos.count, let url = URL(string: shop.photos[i]) {
                            CachedAsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let img):
                                    img.resizable()
                                       .scaledToFill()
                                       .frame(height: 100)
                                       .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
                                case .failure:
                                    photoPlaceholder
                                default:
                                    G.kraft
                                        .frame(height: 100)
                                        .shimmering()
                                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
                                }
                            }
                        } else {
                            photoPlaceholder
                        }

                        // Pro lock overlay for photos 4+
                        if i >= 3 && !isPremium {
                            RoundedRectangle(cornerRadius: G.Radius.small)
                                .fill(.black.opacity(0.6))
                            Image(systemName: "lock.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(height: 100)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if i >= 3 && !isPremium { onPro() }
                        else if i < shop.photos.count { onOpenPhoto(i) }
                    }
                }
            }

            if shop.photos.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 30)).foregroundStyle(G.lightRoast)
                    Text("No photos yet")
                        .font(G.sans(14)).foregroundStyle(G.lightRoast)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
            }

            if !isPremium {
                Text("See every photo of every shop with Grounds Pro")
                    .font(G.sans(13)).foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center).padding(.top, 4)
                GButton("See Grounds Pro", icon: "crown.fill", style: .gold, action: onPro)
            }
        }
    }

    private var photoPlaceholder: some View {
        RoundedRectangle(cornerRadius: G.Radius.small)
            .fill(G.kraft)
            .overlay(Image(systemName: "photo").foregroundStyle(G.lightRoast))
    }
}

struct InfoTab: View {
    let shop: CoffeeShop

    var body: some View {
        VStack(spacing: 16) {

            // ── Contact ────────────────────────────────────────────────────────
            if shop.phoneNumber != nil || shop.website != nil {
                PaperCard(padding: 14) {
                    VStack(spacing: 0) {
                        if let phone = shop.phoneNumber {
                            InfoRow(icon: "phone.fill", color: G.sage, label: phone) {
                                if let url = URL(string: "tel:\(phone.filter { $0.isNumber })") {
                                    UIApplication.shared.open(url)
                                }
                            }
                        }
                        if shop.phoneNumber != nil && shop.website != nil {
                            Divider().background(G.kraftLine)
                        }
                        if let web = shop.website {
                            let display = web.replacingOccurrences(of: "https://", with: "")
                                            .replacingOccurrences(of: "http://", with: "")
                                            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                            InfoRow(icon: "globe", color: G.stampRed, label: display) {
                                if let url = URL(string: web) { UIApplication.shared.open(url) }
                            }
                        }
                    }
                }
            }

            // ── Hours ──────────────────────────────────────────────────────────
            PaperCard(padding: 14) {
                VStack(spacing: 0) {
                    let days = ["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"]
                    let today = days[max(0, Calendar.current.component(.weekday, from: Date()) - 2)]

                    ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                        let isToday  = day == today
                        let hoursStr = shop.hours[day] ?? "Hours unavailable"

                        HStack {
                            Text(day)
                                .font(G.sans(13, weight: isToday ? .semibold : .regular))
                                .foregroundStyle(G.darkRoast)
                            Spacer()
                            Text(hoursStr)
                                .font(G.mono(13))
                                .foregroundStyle(isToday ? G.stampRed : G.lightRoast)
                        }
                        .padding(.vertical, 9)

                        if i < days.count - 1 {
                            Divider().background(G.kraftLine)
                        }
                    }
                }
            }

            if shop.placeID != nil {
                Text("Data provided by Google")
                    .font(G.mono(10))
                    .foregroundStyle(G.lightRoast)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
        }
    }
}

struct InfoRow: View {
    let icon: String
    let color: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(color.opacity(0.12)).frame(width: 32, height: 32)
                    Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color)
                }
                Text(label)
                    .font(G.sans(13))
                    .foregroundStyle(G.darkRoast.opacity(0.85))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11))
                    .foregroundStyle(G.lightRoast)
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }
}

struct CheckInConfirmView: View {
    let shop: CoffeeShop
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var notifications: NotificationManager
    @EnvironmentObject var community: CommunityService
    @Environment(\.dismiss) var dismiss

    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var isSharing = false

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            VStack(spacing: 20) {
                // The stamp landing — the signature check-in moment
                StampMark(symbol: String(shop.name.prefix(1)).uppercased(), size: 90, rotation: -6)

                Text("Checked in").font(G.serif(26, weight: .bold)).foregroundStyle(G.darkRoast)
                Text(shop.name).font(G.sans(17)).foregroundStyle(G.darkRoast.opacity(0.8))

                if let selectedImage {
                    Image(uiImage: selectedImage)
                        .resizable().scaledToFill()
                        .frame(width: 120, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                } else {
                    PhotosPicker(selection: $selectedItem, matching: .images) {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.fill").font(.system(size: 22))
                            Text("Add a photo").font(G.sans(12, weight: .medium))
                        }
                        .foregroundStyle(G.lightRoast)
                        .frame(width: 90, height: 90)
                        .background(G.kraft)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                    }
                }

                if let error = community.errorMessage {
                    Text(error)
                        .font(G.sans(11))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 30)
                }

                GButton(isSharing ? "Sharing…" : "Done") {
                    share()
                }
                .disabled(isSharing)
                .padding(.horizontal, 40)
            }
            .padding(.vertical, 24)
        }
        .presentationDetents([.height(selectedImage == nil ? 340 : 440)])
        .onChange(of: selectedItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                }
            }
        }
    }

    private func share() {
        isSharing = true
        Task {
            await community.postCheckIn(
                shopID:   shop.id,
                shopName: shop.name,
                userID:   auth.currentUser.id,
                userName: auth.currentUser.name,
                photo:    selectedImage,
                caption:  nil
            )
            notifications.refresh()   // streak and nearby plans change after a check-in
            isSharing = false
            dismiss()
        }
    }
}

// MARK: - Full-screen photo viewer

struct PhotoViewerStart: Identifiable {
    let index: Int
    var id: Int { index }
}

/// Swipeable full-screen photos, opened by tapping the hero image or a photo in the grid.
struct PhotoViewer: View {
    let photos: [String]
    /// Google's photos carry Google's attribution; visitors' review photos don't.
    var isFromGoogle = true
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss

    init(photos: [String], startIndex: Int, isFromGoogle: Bool = true) {
        self.photos = photos
        self.isFromGoogle = isFromGoogle
        _index = State(initialValue: min(max(0, startIndex), max(0, photos.count - 1)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(photos.indices, id: \.self) { i in
                    CachedAsyncImage(url: URL(string: photos[i])) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable().scaledToFit()
                        case .failure:
                            Image(systemName: "photo")
                                .font(.system(size: 40))
                                .foregroundStyle(.white.opacity(0.4))
                        default:
                            ProgressView().tint(.white)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
            .ignoresSafeArea()
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    // Photographer credit for the photo on screen (required by Google).
                    if photos.indices.contains(index) {
                        let credits = PhotoCredits.shared.credits(for: photos[index])
                        if !credits.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "camera.fill").font(.system(size: 10))
                                ForEach(Array(credits.enumerated()), id: \.offset) { _, credit in
                                    if let url = credit.profileURL {
                                        Link(credit.name, destination: url).underline()
                                    } else {
                                        Text(credit.name)
                                    }
                                }
                            }
                            .font(G.sans(13, weight: .medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        }
                    }
                    if isFromGoogle { GoogleMapsAttribution(onDark: true) }
                }
                .padding(.leading, 20)
                .padding(.bottom, 12)
            }

            // Close on the left, like the shop page's own X.
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(.white.opacity(0.15), in: Circle())
                }
                .accessibilityLabel("Close")
                Spacer()
                if photos.count > 1 {
                    Text("\(index + 1) of \(photos.count)")
                        .font(G.mono(12))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
    }
}
