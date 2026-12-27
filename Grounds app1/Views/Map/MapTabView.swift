import SwiftUI
import MapKit

struct MapTabView: View {
    @EnvironmentObject var auth: AuthService
    @StateObject private var vm   = MapViewModel()
    @StateObject private var loc  = LocationService()
    @EnvironmentObject private var notifications: NotificationManager
    @EnvironmentObject private var promos: ShopPromoService
    @State private var showDetail       = false
    /// True while the map glides to a shop we just opened, so that move doesn't
    /// count as the person panning (which would offer "Search This Area").
    @State private var isAutoPanning    = false
    @State private var showFilters      = false
    @State private var showSubscription = false
    @State private var showSearchHere   = false
    @State private var nearbySheetState: NearbySheetState = .peek

    /// Space our custom (non-system) tab bar occupies — the panel stays above it always,
    /// unlike a real .sheet() which docks flush to the screen edge and would cover it.
    /// Measured live from the actual tab bar (see ContentView) rather than guessed, so
    /// the panel's bottom edge always touches the tab bar's top edge exactly, with no
    /// gap of map showing between them.
    @Environment(\.tabBarHeight) private var tabBarClearance
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35),
            span:   MKCoordinateSpan(latitudeDelta: 60.0, longitudeDelta: 60.0)
        )
    )

    var body: some View {
        GeometryReader { geo in
            mapContent(availableHeight: geo.size.height)
        }
    }

    /// Room the expanded panel can fill: full screen minus enough headroom to keep
    /// the search bar reachable, minus the tab bar's own space.
    private func expandedHeight(for screenHeight: CGFloat) -> CGFloat {
        max(300, screenHeight - 210 - tabBarClearance)
    }

    /// Pin (or list row) → page: the pin pops to its selected size, the map glides to
    /// center the shop, and the page rises a beat later. Closing leaves the map
    /// framed on the shop you were just reading about.
    private func openShop(_ shop: CoffeeShop) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) {
            vm.selectShop(shop)
        }
        isAutoPanning = true
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(MKCoordinateRegion(center: shop.coordinate, span: vm.mapRegion.span))
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(170))
            withAnimation(.spring(response: 0.42, dampingFraction: 0.88)) { showDetail = true }
        }
    }

    @ViewBuilder
    private func mapContent(availableHeight: CGFloat) -> some View {
        let panelMaxHeight = expandedHeight(for: availableHeight)
        ZStack(alignment: .top) {

            // ── Map ───────────────────────────────────────────────────────────
            // Modern MapKit SwiftUI API (not the deprecated coordinateRegion
            // initializer) so we can strip Apple's default POI clutter
            // (hotels, theaters, generic stores) and let our own coffee-shop
            // pins be the only thing on the map.
            Map(position: $cameraPosition) {
                UserAnnotation()
                // Pins stay put while the panel is dragged. Removing them at the start
                // of a drag (an old workaround) made every pin blink out and rebuilt the
                // whole map on the first frame of the pull, which was its own hitch.
                ForEach(vm.filteredShops) { shop in
                    // Anchored at the bottom so the pin's tip sits on the shop.
                    Annotation(shop.name, coordinate: shop.coordinate, anchor: .bottom) {
                        ShopPin(shop: shop, isSelected: vm.selectedShop?.id == shop.id,
                                hasOffer: promos.hasOffer(shop.id))
                            .onTapGesture { openShop(shop) }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll, showsTraffic: false))
            .mapControlVisibility(.hidden)
            .sensoryFeedback(.selection, trigger: vm.selectedShop?.id) { _, id in id != nil }
            // Force light map tiles regardless of the app's forced dark color scheme —
            // Apple's light-mode street colors (cream/warm grey, not navy) sit much
            // closer to the paper palette than the dark tiles did.
            .colorScheme(.light)
            .ignoresSafeArea()
            .onAppear {
                loc.requestPermission()
                loc.start()
            }
            // Snap to user's real location the first time GPS locks on
            .onChange(of: loc.location) { _, newLocation in
                guard let newLocation, !vm.hasCenteredOnUser else { return }
                vm.hasCenteredOnUser = true
                vm.centerOnUser(newLocation)
            }
            // Initial fetch of mock/fallback data on first load
            .task { await vm.fetchNearby() }
            // Re-plan notifications ("a shop you haven't tried is nearby") as shops load.
            .onChange(of: vm.shops.count) { _, _ in
                notifications.refresh(shops: vm.shops, location: loc.location)
            }
            // Offers from verified shop owners for the shops on the map.
            .task(id: vm.shops.map(\.id)) {
                await promos.refresh(placeIDs: vm.shops.map(\.id))
            }
            #if DEBUG
            // Testing: -debugOpenShop <place ID> opens that shop once it's on the map.
            .onChange(of: vm.shops.count) { _, _ in
                guard let id = UserDefaults.standard.string(forKey: "debugOpenShop"),
                      vm.selectedShop == nil, let shop = vm.shops.first(where: { $0.id == id }) else { return }
                UserDefaults.standard.removeObject(forKey: "debugOpenShop")
                openShop(shop)
            }
            #endif
            // Tapped a notification about a shop: open its page.
            .task(id: notifications.shopToOpen?.id) {
                guard let shop = notifications.shopToOpen else { return }
                notifications.shopToOpen = nil
                openShop(vm.shops.first { $0.id == shop.id } ?? shop)
            }
            // Programmatic region changes (centering on user) drive the camera
            .onChange(of: vm.cameraRevision) { _, _ in
                cameraPosition = .region(vm.mapRegion)
            }
            // User panning updates vm.mapRegion (used for "search this area" + distance calc)
            .onMapCameraChange(frequency: .onEnd) { context in
                vm.mapRegion = context.region
                if isAutoPanning {
                    isAutoPanning = false
                } else if vm.hasCenteredOnUser {
                    withAnimation { showSearchHere = true }
                }
            }
            // Re-search when user submits a text search
            .onChange(of: vm.searchText) { _, query in
                guard query.count > 2 else { return }
                Task { await vm.fetchNearby(region: vm.mapRegion) }
            }

            // ── Top bar ───────────────────────────────────────────────────────
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    // Logo: the same bean pin and serif wordmark as joingrounds.app
                    HStack(spacing: 8) {
                        Image("GroundsLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20)
                        Text("grounds")
                            .font(G.serifFixed(24, weight: .bold))
                            .tracking(-0.24)
                            .foregroundStyle(G.darkRoast)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Grounds")
                    .accessibilityAddTraits(.isHeader)

                    Spacer()

                    // Pro badge
                    if !auth.currentUser.isPremium {
                        Button { showSubscription = true } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "crown.fill").font(.system(size: 11))
                                Text("Go Pro").font(G.sans(12, weight: .semibold))
                            }
                            .foregroundStyle(G.parchment)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(G.stampRed)
                            .clipShape(Capsule())
                        }
                    }

                    // Filter button
                    Button { showFilters.toggle() } label: {
                        Image(systemName: vm.filterTag != nil ? "line.3.horizontal.decrease.circle.fill"
                                                              : "line.3.horizontal.decrease.circle")
                            .font(.system(size: 22))
                            .foregroundStyle(vm.filterTag != nil ? G.stampRed : G.darkRoast)
                    }
                }

                // Search bar
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(G.lightRoast)
                    TextField("Search coffee shops…", text: $vm.searchText)
                        .font(G.sans(15))
                        .foregroundStyle(G.darkRoast)
                        .submitLabel(.search)
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: G.Radius.card))

                // Filter chips
                if showFilters {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            FilterChip(label: "Open Now",
                                       icon: "clock.fill",
                                       isActive: vm.showOnlyOpen) {
                                vm.showOnlyOpen.toggle()
                            }
                            ForEach(vm.allTags, id: \.self) { tag in
                                FilterChip(label: tag.capitalized,
                                           isActive: vm.filterTag == tag) {
                                    vm.filterTag = vm.filterTag == tag ? nil : tag
                                }
                            }
                        }
                        .padding(.trailing, 16)
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 56)
            .padding(.bottom, 12)
            .background(
                LinearGradient(
                    colors: [G.parchment.opacity(0.97), G.parchment.opacity(0)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
            )

            // ── "Search this area" button (mid-screen) ───────────────────────
            if showSearchHere && !vm.isSearching {
                VStack {
                    Spacer().frame(height: showFilters ? 208 : 160)
                    Button {
                        showSearchHere = false
                        vm.fetchForVisibleRegion()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Search this area")
                                .font(G.sans(13, weight: .semibold))
                        }
                        .foregroundStyle(G.darkRoast)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.2), radius: 8)
                    }
                    Spacer()
                }
                .transition(.scale.combined(with: .opacity))
            }

            // ── Couldn't load (Google unavailable) ────────────────────────────
            if vm.dataSource == .failed && !vm.isSearching {
                VStack {
                    Spacer().frame(height: showFilters ? 208 : 160)
                    HStack(spacing: 10) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(G.stampRed)
                        Text(vm.shops.isEmpty ? "Couldn't load coffee shops" : "Couldn't load shops here")
                            .font(G.sans(12, weight: .medium))
                            .foregroundStyle(G.darkRoast)
                        Button("Try again") { vm.retryFetch() }
                            .font(G.sans(12, weight: .bold))
                            .foregroundStyle(G.stampRed)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                }
                .transition(.opacity)
            }

            // ── Loading spinner ───────────────────────────────────────────────
            if vm.isSearching {
                VStack {
                    Spacer().frame(height: showFilters ? 208 : 160)
                    HStack(spacing: 8) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(G.stampRed)
                            .symbolEffect(.pulse)
                        Text("Finding coffee nearby…")
                            .font(G.sans(12, weight: .medium))
                            .foregroundStyle(G.darkRoast)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                }
                .transition(.opacity)
            }

            // ── Notch when the nearby panel has been swiped away entirely ─────
            // Tap or drag it up to bring the panel back.
            if nearbySheetState == .hidden && !showDetail {
                VStack {
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            nearbySheetState = .peek
                        }
                    } label: {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .frame(width: 56, height: 26)
                            .overlay(
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(G.darkRoast)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 8)
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .onEnded { value in
                                if value.translation.height < -8 {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        nearbySheetState = .peek
                                    }
                                }
                            }
                    )
                    .padding(.bottom, tabBarClearance + 6)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // ── Nearby shops — a custom draggable panel (not a system sheet, which
            // would dock flush to the screen edge and cover our custom tab bar).
            // Drag the handle to peek/expand/hide; tap a shop to open its detail.
            // Stays mounted while a shop's page is open, so closing it returns you to
            // the same panel height, scroll position and filters.
            VStack {
                Spacer()
                NearbyPanel(
                    shops: vm.filteredShops,
                    state: $nearbySheetState,
                    userLocation: loc.location,
                    searchedArea: vm.searchedArea,
                    maxHeight: panelMaxHeight,
                    isLoading: vm.isSearching,
                    onNearMe: {
                        if let here = loc.location { vm.centerOnUser(here) } else { vm.searchedArea = nil }
                    }
                ) { shop in
                    openShop(shop)
                }
                // Fixed clip window matching the panel's own fixed maxHeight — the
                // panel offsets itself within this; the window itself never resizes.
                .frame(height: panelMaxHeight, alignment: .top)
                .clipped()
                .padding(.bottom, tabBarClearance)
            }
            // Left visible (just not tappable) under the shop page, which fully covers
            // it — so it's already in place as the page slides away, instead of
            // fading in afterwards and leaving a moment of bare map.
            .allowsHitTesting(!showDetail)

            // ── Shop page — shown inside the tab, not as a draggable sheet ────
            // Sits above the tab bar, can't be dragged, closes only with its X.
            if showDetail, let shop = vm.selectedShop {
                ShopDetailView(initialShop: shop, vm: vm, userLocation: loc.location) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.92)) { showDetail = false }
                }
                .padding(.bottom, tabBarClearance)
                // Rises from the bottom and sinks back down, so pulling the page down
                // to close continues in the same direction instead of jumping sideways.
                .transition(.move(edge: .bottom))
                .zIndex(10)
            }
        }
        .sheet(isPresented: $showSubscription) {
            SubscriptionView()
        }
    }
}

// MARK: - Nearby Panel States
/// "expanded" has no fixed height — it fills all the way down to the tab bar (computed by
/// the caller via GeometryReader), so there's never a gap of map showing beneath the list.
enum NearbySheetState {
    case hidden, peek, expanded

    static let peekHeight: CGFloat = 130

    func targetHeight(maxHeight: CGFloat) -> CGFloat {
        switch self {
        case .hidden:   return 0
        case .peek:     return Self.peekHeight
        case .expanded: return maxHeight
        }
    }

    /// Which state to settle into after a drag ends, based on the live (pre-snap) height.
    static func settling(currentHeight: CGFloat, maxHeight: CGFloat) -> NearbySheetState {
        let candidates: [(NearbySheetState, CGFloat)] = [(.hidden, 0), (.peek, peekHeight), (.expanded, maxHeight)]
        return candidates.min(by: { abs($0.1 - currentHeight) < abs($1.1 - currentHeight) })!.0
    }
}

// MARK: - Map Pin
/// A clean circular photo marker (no pointer tail) — modern map-pin style used by
/// most photo-forward discovery apps, instead of the classic skeuomorphic pin bubble.
struct ShopPin: View {
    let shop: CoffeeShop
    let isSelected: Bool
    var hasOffer: Bool = false

    /// The Grounds logo pin. No Google photo per pin, which saves a billed
    /// request for every shop on the map.
    private var height: CGFloat { isSelected ? 54 : 38 }

    var body: some View {
        GroundsPinMark(selected: isSelected)
            .frame(width: height * GroundsPinShape.aspect, height: height)
            .overlay(alignment: .topTrailing) {
                if hasOffer { OfferPinBadge(size: isSelected ? 22 : 17).offset(x: 7, y: -5) }
            }
            .animation(.spring(response: 0.3), value: isSelected)
            .accessibilityLabel(hasOffer ? "\(shop.name), has an offer" : shop.name)
    }
}

/// The logo from grounds-pin-bean.svg (viewBox 14 8 72 106): a red teardrop pin
/// with a cream coffee-bean crease, redrawn as vector paths.
struct GroundsPinMark: View {
    var selected = false

    var body: some View {
        ZStack {
            // Flat offset shadow; cheaper than a blur with dozens of pins on screen.
            GroundsPinShape()
                .fill(.black.opacity(0.18))
                .offset(y: 1.5)
            GroundsPinShape()
                .fill(Color(hex: "B4432F"))
            GroundsPinShape()
                .stroke(selected ? G.darkRoast : G.parchment, lineWidth: selected ? 2 : 1.2)
            GroundsPinBean()
                .fill(Color(hex: "F6EEE1"))
        }
    }
}

struct GroundsPinShape: Shape {
    static let aspect: CGFloat = 72.0 / 106.0

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 72, sy = rect.height / 106
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 14) * sx, y: rect.minY + (y - 8) * sy)
        }
        var p = Path()
        p.move(to: pt(50, 114))
        p.addCurve(to: pt(14, 44), control1: pt(38, 98), control2: pt(14, 70))
        // Top half-circle: radius 36 around (50, 44), from the left edge over the top.
        p.addArc(center: pt(50, 44), radius: 36 * sx,
                 startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        p.addCurve(to: pt(50, 114), control1: pt(86, 70), control2: pt(62, 98))
        p.closeSubpath()
        return p
    }
}

/// The cream bean crease from grounds-pin-bean.svg, as a filled shape.
struct GroundsPinBean: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 72, sy = rect.height / 106
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + (x - 14) * sx, y: rect.minY + (y - 8) * sy)
        }
        var p = Path()
        p.move(to: pt(52, 14))
        p.addCurve(to: pt(47.29, 17.05), control1: pt(51.22, 14.51), control2: pt(48.7, 15.88))
        p.addCurve(to: pt(43.54, 21.02), control1: pt(45.88, 18.22), control2: pt(44.65, 19.6))
        p.addCurve(to: pt(40.65, 25.56), control1: pt(42.43, 22.44), control2: pt(41.46, 23.98))
        p.addCurve(to: pt(38.65, 30.53), control1: pt(39.83, 27.15), control2: pt(39.16, 28.83))
        p.addCurve(to: pt(37.6, 35.76), control1: pt(38.15, 32.23), control2: pt(37.79, 34))
        p.addCurve(to: pt(37.51, 41.1), control1: pt(37.41, 37.52), control2: pt(37.37, 39.33))
        p.addCurve(to: pt(38.39, 46.4), control1: pt(37.64, 42.88), control2: pt(37.93, 44.67))
        p.addCurve(to: pt(40.26, 51.5), control1: pt(38.85, 48.14), control2: pt(39.48, 49.86))
        p.addCurve(to: pt(43.11, 56.22), control1: pt(41.05, 53.13), control2: pt(42, 54.74))
        p.addCurve(to: pt(46.89, 60.39), control1: pt(44.21, 57.7), control2: pt(45.81, 59.21))
        p.addCurve(to: pt(49.63, 63.29), control1: pt(47.98, 61.57), control2: pt(48.8, 62.27))
        p.addCurve(to: pt(51.85, 66.54), control1: pt(50.45, 64.32), control2: pt(51.19, 65.4))
        p.addCurve(to: pt(53.55, 70.1), control1: pt(52.5, 67.67), control2: pt(53.07, 68.87))
        p.addCurve(to: pt(54.72, 73.94), control1: pt(54.03, 71.33), control2: pt(54.42, 72.62))
        p.addCurve(to: pt(55.31, 78.02), control1: pt(55.01, 75.26), control2: pt(55.22, 76.63))
        p.addCurve(to: pt(55.29, 82.27), control1: pt(55.41, 79.4), control2: pt(55.41, 80.83))
        p.addCurve(to: pt(54.59, 86.64), control1: pt(55.17, 83.7), control2: pt(54.95, 85.17))
        p.addCurve(to: pt(53.17, 91.06), control1: pt(54.24, 88.1), control2: pt(53.78, 89.59))
        p.addCurve(to: pt(50.95, 95.48), control1: pt(52.56, 92.54), control2: pt(51.81, 93.99))
        p.addCurve(to: pt(48, 100), control1: pt(50.09, 96.97), control2: pt(48.49, 99.25))
        p.addCurve(to: pt(52.61, 96.87), control1: pt(48.77, 99.48), control2: pt(51.23, 98.06))
        p.addCurve(to: pt(56.3, 92.89), control1: pt(54, 95.69), control2: pt(55.21, 94.31))
        p.addCurve(to: pt(59.15, 88.36), control1: pt(57.39, 91.47), control2: pt(58.35, 89.94))
        p.addCurve(to: pt(61.13, 83.43), control1: pt(59.96, 86.78), control2: pt(60.62, 85.12))
        p.addCurve(to: pt(62.19, 78.23), control1: pt(61.63, 81.74), control2: pt(61.99, 79.99))
        p.addCurve(to: pt(62.31, 72.92), control1: pt(62.39, 76.48), control2: pt(62.43, 74.69))
        p.addCurve(to: pt(61.46, 67.64), control1: pt(62.19, 71.16), control2: pt(61.91, 69.37))
        p.addCurve(to: pt(59.64, 62.55), control1: pt(61.02, 65.91), control2: pt(60.41, 64.19))
        p.addCurve(to: pt(56.85, 57.82), control1: pt(58.87, 60.91), control2: pt(57.94, 59.31))
        p.addCurve(to: pt(53.11, 53.61), control1: pt(55.76, 56.33), control2: pt(54.18, 54.8))
        p.addCurve(to: pt(50.41, 50.68), control1: pt(52.04, 52.42), control2: pt(51.23, 51.71))
        p.addCurve(to: pt(48.25, 47.41), control1: pt(49.6, 49.64), control2: pt(48.88, 48.55))
        p.addCurve(to: pt(46.6, 43.85), control1: pt(47.61, 46.28), control2: pt(47.06, 45.09))
        p.addCurve(to: pt(45.47, 40.03), control1: pt(46.13, 42.62), control2: pt(45.75, 41.34))
        p.addCurve(to: pt(44.9, 35.99), control1: pt(45.19, 38.72), control2: pt(44.99, 37.37))
        p.addCurve(to: pt(44.93, 31.78), control1: pt(44.81, 34.61), control2: pt(44.81, 33.2))
        p.addCurve(to: pt(45.61, 27.44), control1: pt(45.05, 30.35), control2: pt(45.26, 28.9))
        p.addCurve(to: pt(46.99, 23.03), control1: pt(45.95, 25.98), control2: pt(46.4, 24.51))
        p.addCurve(to: pt(49.14, 18.6), control1: pt(47.58, 21.56), control2: pt(48.31, 20.1))
        p.addCurve(to: pt(52, 14), control1: pt(49.98, 17.09), control2: pt(51.52, 14.77))
        p.closeSubpath()
        return p
    }
}

// MARK: - Filter Chip
struct FilterChip: View {
    let label: String
    var icon: String? = nil
    let isActive: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 10)) }
                Text(label).font(G.sans(12, weight: .medium))
            }
            .foregroundStyle(isActive ? G.parchment : G.darkRoast)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(isActive ? G.stampRed : G.kraft)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(isActive ? Color.clear : G.kraftLine, lineWidth: 1))
        }
    }
}

// MARK: - Sort / Range
enum NearbySortOption: String, CaseIterable {
    case rating   = "Top Rated"
    case distance = "Nearest"
    var icon: String { self == .rating ? "star.fill" : "location.fill" }
}

enum NearbyRange: Double, CaseIterable {
    case half   = 0.5
    case one    = 1
    case three  = 3
    case five   = 5
    case ten    = 10
    case any    = 100000
    var label: String { self == .any ? "Any distance" : "< \(rawValue == 0.5 ? "½" : String(format: "%.0f", rawValue)) mi" }
}

// MARK: - Nearby Panel
/// Custom draggable bottom panel — not a system .sheet(), which docks flush to the
/// screen edge and would cover our custom tab bar. Only the handle/header carries the
/// drag gesture, so the list underneath scrolls normally without fighting the pan.
/// "expanded" fills all the way down to the tab bar (maxHeight, computed by the
/// caller) so there's never a gap of map visible below the list.
struct NearbyPanel: View {
    let shops: [CoffeeShop]
    @Binding var state: NearbySheetState
    let userLocation: CLLocation?
    /// Set after "Search this area": the list follows that area, not the person.
    var searchedArea: MKCoordinateRegion? = nil
    let maxHeight: CGFloat
    var isLoading: Bool = false
    var onNearMe: () -> Void = {}
    let onSelect: (CoffeeShop) -> Void

    // Plain @State (not @GestureState) — we need to reset this in the exact same
    // withAnimation transaction as `state` on release, so the two never race each
    // other and cause the panel to visibly snap before easing to its final height.
    @State private var dragTranslation: CGFloat = 0

    @State private var sortOption: NearbySortOption = .rating
    @State private var range: NearbyRange = .any

    // Sorted/filtered once when its inputs actually change, not on every drag frame —
    // this used to be a computed property re-evaluated (with per-shop distance calcs
    // and a full sort) on every single onChanged callback during a drag, which is what
    // was actually causing the stutter, worse the longer/slower the drag lasted.
    @State private var displayedShops: [(shop: CoffeeShop, miles: Double?)] = []

    private var visibleHeight: CGFloat {
        min(max(0, state.targetHeight(maxHeight: maxHeight) - dragTranslation), maxHeight)
    }

    /// The panel is always laid out at a fixed `maxHeight` and pushed down by this
    /// amount instead of having its frame resized — offset is a pure GPU compositing
    /// transform with no layout pass, while resizing the frame forces the ScrollView
    /// and every row inside it to redo layout on every single drag frame. That relayout
    /// churn (not the animation timing) was the actual source of the stutter.
    private var panelOffsetY: CGFloat {
        maxHeight - visibleHeight
    }

    private func miles(from origin: CLLocation?, to shop: CoffeeShop) -> Double? {
        guard let origin else { return nil }
        let shopLocation = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
        return origin.distance(from: shopLocation) / 1609.34
    }

    private func isInside(_ area: MKCoordinateRegion, _ shop: CoffeeShop) -> Bool {
        abs(shop.latitude - area.center.latitude) <= area.span.latitudeDelta / 2 &&
        abs(shop.longitude - area.center.longitude) <= area.span.longitudeDelta / 2
    }

    /// Changes whenever the searched area does (MKCoordinateRegion isn't Equatable).
    private var areaKey: [Double] {
        guard let a = searchedArea else { return [] }
        return [a.center.latitude, a.center.longitude, a.span.latitudeDelta, a.span.longitudeDelta]
    }

    private func recomputeDisplayedShops() {
        // Sort and range are measured from the searched area's center when there is
        // one, otherwise from the person. Rows always show distance from the person.
        let origin = searchedArea.map { CLLocation(latitude: $0.center.latitude, longitude: $0.center.longitude) }
            ?? userLocation
        var pool = shops
        if let searchedArea { pool = pool.filter { isInside(searchedArea, $0) } }
        var rows = pool.map { (shop: $0, miles: miles(from: userLocation, to: $0), key: miles(from: origin, to: $0)) }
        if range != .any {
            rows = rows.filter { ($0.key ?? 0) <= range.rawValue }
        }
        switch sortOption {
        case .rating:
            rows.sort { ($0.shop.rating ?? 0) > ($1.shop.rating ?? 0) }
        case .distance:
            rows.sort { ($0.key ?? .greatestFiniteMagnitude) < ($1.key ?? .greatestFiniteMagnitude) }
        }
        displayedShops = rows.map { (shop: $0.shop, miles: $0.miles) }
    }

    private var headerTitle: String {
        if displayedShops.isEmpty && isLoading { return "Finding shops…" }
        let place = searchedArea == nil ? "nearby" : "in this area"
        return displayedShops.count == 1 ? "1 shop \(place)" : "\(displayedShops.count) shops \(place)"
    }

    /// One gesture handles both drag-to-resize (tracking the finger 1:1 from the very
    /// first point of contact) and tap-to-toggle (a release with near-zero movement) —
    /// combining a separate DragGesture + onTapGesture caused the system to briefly
    /// hesitate deciding which one a slow, deliberate pull-up was.
    ///
    /// Measured in the GLOBAL coordinate space on purpose. The handle lives inside the
    /// panel, and the panel moves (via .offset) as you drag, so measuring in the
    /// handle's own local space meant every frame's translation was relative to a
    /// surface that had just moved under the finger. That feedback loop is what made
    /// slow pulls shake and jump; screen coordinates don't move, so the panel now
    /// tracks the finger 1:1.
    private var handleGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                dragTranslation = value.translation.height
            }
            .onEnded { value in
                let base = state.targetHeight(maxHeight: maxHeight)
                // A slow pull settles where you let go; a flick carries in its direction.
                let projected = value.translation.height
                    + (value.predictedEndTranslation.height - value.translation.height) * 0.35
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    if abs(value.translation.height) < 6 {
                        state = state == .expanded ? .peek : .expanded
                    } else {
                        state = NearbySheetState.settling(currentHeight: base - projected,
                                                          maxHeight: maxHeight)
                    }
                    // Reset in the SAME transaction as `state`, so there's one smooth
                    // animation from wherever the finger let go to the settled height.
                    dragTranslation = 0
                }
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Drag handle — the only part that carries the pan gesture, so the filter
            // menus below and the list's own scrolling never fight it for touches.
            VStack(spacing: 8) {
                Capsule().fill(G.kraftLine).frame(width: 40, height: 5)
                HStack {
                    Text(headerTitle)
                        .font(G.serif(17, weight: .semibold))
                        .foregroundStyle(G.darkRoast)
                        .contentTransition(.numericText())
                    Spacer()
                    if searchedArea != nil {
                        Button(action: onNearMe) {
                            Label("Near me", systemImage: "location.fill")
                                .font(G.sans(13, weight: .semibold))
                                .foregroundStyle(G.stampRed)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(G.kraft, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                    }
                    Image(systemName: state == .expanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(G.lightRoast)
                }
                .padding(.horizontal, 20)
            }
            .padding(.top, 10)
            .padding(.bottom, 8)
            .contentShape(Rectangle())
            .gesture(handleGesture)
            .tourAnchor("map.panel")

            // Filters + list live in their own Equatable subview (below) so that
            // dragging — which only ever mutates `dragTranslation` on this struct —
            // doesn't force SwiftUI to reconstruct and re-diff all ~20+ rows (with
            // their own Menus, text formatting, and thumbnails) on every single touch
            // sample. That per-frame reconstruction was the remaining source of lag on
            // slow drags even after the shadow was fixed. .equatable() lets SwiftUI
            // check "did the actual content change?" first and skip calling body when
            // it didn't, instead of unconditionally re-evaluating it every frame.
            NearbyPanelContent(
                displayedShops: displayedShops,
                isLoading: isLoading,
                sortOption: sortOption,
                range: range,
                onSortChange: { sortOption = $0 },
                onRangeChange: { range = $0 },
                onSelect: onSelect
            )
            .equatable()
            // A light tick when the panel settles at a new height.
            .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: state)
        }
        // Always laid out at full height — never reflows mid-drag. Visibility is
        // controlled purely by the .offset() below; the caller clips the fixed
        // maxHeight window this sits inside.
        .frame(height: maxHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(G.parchment)
        .clipShape(.rect(topLeadingRadius: 22, topTrailingRadius: 22))
        .overlay(
            // Only the top/side edges are stroked — matching the clip shape's own
            // asymmetric rounding — so no border line draws along the bottom edge
            // where this meets the tab bar. A full RoundedRectangle stroke there
            // was drawing a visible seam even though the fills already matched.
            UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0, topTrailingRadius: 22)
                .stroke(G.kraftLine, lineWidth: 1)
                .opacity(state == .hidden ? 0 : 1)
        )
        // Flatten into one layer before shadowing — without this, .shadow() draws a
        // separate blur pass behind every individual child (every row, every icon,
        // every piece of text) instead of one pass behind the whole panel. With 20+
        // rows in the list that's dozens of redundant blur passes recomposited on
        // every single drag frame, which is what was actually causing the stutter on
        // slow drags (more onChanged events = more accumulated per-frame cost).
        .compositingGroup()
        .shadow(color: .black.opacity(state == .hidden ? 0 : 0.12), radius: 12, y: -6)
        .offset(y: panelOffsetY)
        .onAppear { recomputeDisplayedShops() }
        .onChange(of: shops) { _, _ in recomputeDisplayedShops() }
        .onChange(of: sortOption) { _, _ in recomputeDisplayedShops() }
        .onChange(of: range) { _, _ in recomputeDisplayedShops() }
        .onChange(of: areaKey) { _, _ in recomputeDisplayedShops() }
        .onChange(of: userLocation) { _, _ in recomputeDisplayedShops() }
    }
}

/// Filters + shop list, split out of NearbyPanel and made Equatable purely for drag
/// performance — see the call site above for why.
private struct NearbyPanelContent: View, Equatable {
    let displayedShops: [(shop: CoffeeShop, miles: Double?)]
    let isLoading: Bool
    let sortOption: NearbySortOption
    let range: NearbyRange
    let onSortChange: (NearbySortOption) -> Void
    let onRangeChange: (NearbyRange) -> Void
    let onSelect: (CoffeeShop) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isLoading == rhs.isLoading &&
        lhs.sortOption == rhs.sortOption &&
        lhs.range == rhs.range &&
        lhs.displayedShops.count == rhs.displayedShops.count &&
        zip(lhs.displayedShops, rhs.displayedShops).allSatisfy {
            $0.shop.id == $1.shop.id && $0.miles == $1.miles
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Sort + range filters — outside the drag handle's hit area so the menus
            // always open reliably instead of competing with the pan gesture.
            HStack(spacing: 8) {
                Menu {
                    ForEach(NearbySortOption.allCases, id: \.self) { option in
                        Button {
                            onSortChange(option)
                        } label: {
                            Label(option.rawValue, systemImage: option.icon)
                        }
                    }
                } label: {
                    FilterPill(icon: sortOption.icon, label: sortOption.rawValue)
                }

                Menu {
                    ForEach(NearbyRange.allCases, id: \.self) { r in
                        Button { onRangeChange(r) } label: { Text(r.label) }
                    }
                } label: {
                    FilterPill(icon: "map", label: range.label)
                }

                Spacer()
                GoogleMapsAttribution()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    if displayedShops.isEmpty && isLoading {
                        ForEach(0..<5, id: \.self) { _ in SkeletonRow() }
                    }
                    ForEach(displayedShops, id: \.shop.id) { entry in
                        Button { onSelect(entry.shop) } label: {
                            NearbyListRow(shop: entry.shop, distanceMiles: entry.miles)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

struct FilterPill: View {
    let icon: String
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(label).font(G.sans(11, weight: .medium))
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(G.darkRoast)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(G.kraft)
        .clipShape(Capsule())
    }
}

struct NearbyListRow: View {
    let shop: CoffeeShop
    var distanceMiles: Double? = nil
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var promos: ShopPromoService

    var body: some View {
        HStack(spacing: 12) {
            ShopThumbnail(urlString: shop.photos.first, size: 60)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(shop.name)
                        .font(G.sans(15, weight: .semibold))
                        .foregroundStyle(G.darkRoast)
                        .lineLimit(1)
                    Spacer()
                    if promos.hasOffer(shop.id) { OfferChip() }
                    if favorites.isFavorited(shop.id) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(G.stampRed)
                    }
                }
                HStack(spacing: 4) {
                    RatingPriceLabel(shop: shop, fontSize: 12)
                    if shop.isOpenNow {
                        Text("·").foregroundStyle(G.lightRoast)
                        Text("Open").font(G.sans(12, weight: .medium)).foregroundStyle(G.sage)
                    }
                    if let distanceMiles {
                        Text("·").foregroundStyle(G.lightRoast)
                        Text(distanceMiles < 0.1 ? "< 0.1 mi" : String(format: "%.1f mi", distanceMiles))
                            .font(G.mono(12)).foregroundStyle(G.stampRed)
                    }
                }
                Text(shop.address)
                    .font(G.sans(12))
                    .foregroundStyle(G.lightRoast)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(G.lightRoast)
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

// MARK: - Shop Thumbnail
struct ShopThumbnail: View {
    let urlString: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let urlString, let url = URL(string: urlString) {
                CachedAsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill().transition(.opacity)
                    case .empty:
                        G.kraft.shimmering()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: G.Radius.small)
            .fill(G.kraft)
            .overlay(
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(G.lightRoast)
            )
    }
}

/// "★ 4.7 · $$" — or "No rating yet" — showing only what Google actually provides.
struct RatingPriceLabel: View {
    let shop: CoffeeShop
    var fontSize: CGFloat = 12

    var body: some View {
        HStack(spacing: 4) {
            if let rating = shop.rating {
                Image(systemName: "star.fill").font(.system(size: fontSize - 1)).foregroundStyle(G.stampRed)
                Text(String(format: "%.1f", rating)).font(G.mono(fontSize)).foregroundStyle(G.darkRoast)
            } else {
                Text("No rating yet").font(G.mono(fontSize)).foregroundStyle(G.lightRoast)
            }
            if let price = shop.priceString {
                Text("·").foregroundStyle(G.lightRoast)
                Text(price).font(G.mono(fontSize)).foregroundStyle(G.lightRoast)
            }
        }
    }
}
