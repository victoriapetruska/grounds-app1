import SwiftUI

// MARK: - Steps

/// The first-login walkthrough. Each step opens the right tab and spotlights the
/// real thing it's describing, so people learn the app itself, not a slideshow.
enum TourStep: Int, CaseIterable {
    case welcome, map, checkIn, stamps, badges, challenges, done

    var tab: Int {
        switch self {
        case .stamps, .badges: return 2
        case .challenges:      return 1
        default:               return 0
        }
    }

    /// The tourAnchor to spotlight; nil centers the card with no spotlight.
    var anchor: String? {
        switch self {
        case .map:        return "map.panel"
        case .stamps:     return "profile.stamps"
        case .badges:     return "profile.badges"
        case .challenges: return "social.segments"
        default:          return nil
        }
    }

    var icon: String {
        switch self {
        case .welcome:    return "cup.and.saucer.fill"
        case .map:        return "map.fill"
        case .checkIn:    return "location.fill"
        case .stamps:     return "seal.fill"
        case .badges:     return "rosette"
        case .challenges: return "flag.checkered"
        case .done:       return "checkmark"
        }
    }

    var title: String {
        switch self {
        case .welcome:    return "Welcome to Grounds"
        case .map:        return "Find shops on the map"
        case .checkIn:    return "Check in when you're there"
        case .stamps:     return "Collect stamps"
        case .badges:     return "Earn badges"
        case .challenges: return "Race your friends"
        case .done:       return "You're all set"
        }
    }

    var message: String {
        switch self {
        case .welcome:
            return "Here's a quick look around. It takes about 30 seconds."
        case .map:
            return "Every pin is an independent coffee shop. No chains. Pull up this list to browse them, or move the map and tap Search this area."
        case .checkIn:
            return "Open a shop and tap Check in. You have to be at the shop, within about 500 feet, so every check-in is real. Keep Location Services on so Grounds knows you've arrived."
        case .stamps:
            return "Every new shop you check in at adds a stamp to your card. Your card shows every place you've been."
        case .badges:
            return "Earn badges for your first check-in, a 3-day streak, 10 shops and more. Tap any badge to see what it takes."
        case .challenges:
            return "Rankings shows who visited the most shops this week. In Battles, challenge a friend to the most shops, most check-ins or the longest streak."
        case .done:
            return "Find a shop nearby and check in to earn your first stamp."
        }
    }

    /// "2 of 5" for the steps between the welcome and the finish.
    var counter: String? {
        let middle = TourStep.allCases.filter { $0 != .welcome && $0 != .done }
        guard let i = middle.firstIndex(of: self) else { return nil }
        return "\(i + 1) of \(middle.count)"
    }

    var next: TourStep? { TourStep(rawValue: rawValue + 1) }
}

// MARK: - Anchors

struct TourAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks a view the tour can spotlight.
    func tourAnchor(_ id: String) -> some View {
        anchorPreference(key: TourAnchorKey.self, value: .bounds) { [id: $0] }
    }
}

extension EnvironmentValues {
    /// The anchor the tour is spotlighting right now, so a tab can scroll it into view
    /// or switch to the right section.
    @Entry var tourFocus: String? = nil
    /// Starts the tour again (Profile › Take the tour again).
    @Entry var startTour: () -> Void = {}
}

// MARK: - Overlay

struct TourOverlay: View {
    let step: TourStep
    /// Resolved inside this overlay's own full-screen geometry, so the spotlight
    /// lines up exactly whatever safe areas the anchored view sits in.
    let spotlight: Anchor<CGRect>?
    let onNext: () -> Void
    let onSkip: () -> Void

    var body: some View {
        GeometryReader { geo in
            let full = CGRect(origin: .zero, size: geo.size)
            let hole = spotlight.map { geo[$0].insetBy(dx: -8, dy: -8) }
            ZStack {
                // Dim everything except the spotlight; taps are held by the tour.
                Path { p in
                    p.addRect(full)
                    if let hole { p.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16)) }
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .onTapGesture {}

                if let hole {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(G.stampRed, lineWidth: 2.5)
                        .frame(width: hole.width, height: hole.height)
                        .position(x: hole.midX, y: hole.midY)
                        .allowsHitTesting(false)
                }

                placedCard(in: geo, hole: hole)
            }
        }
        .ignoresSafeArea()
    }

    /// The card sits right beside the spotlight, on whichever side has more room;
    /// with no spotlight it's centered.
    @ViewBuilder
    private func placedCard(in geo: GeometryProxy, hole: CGRect?) -> some View {
        let sized = card.frame(maxWidth: 420).padding(.horizontal, 20)
        // Above when there's more room above the spotlight than below it.
        if let hole, hole.minY > geo.size.height - hole.maxY {
            VStack { Spacer(minLength: 64); sized }
                .frame(height: max(0, hole.minY - 14))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if let hole {
            VStack { sized; Spacer(minLength: 0) }
                .padding(.top, hole.maxY + 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            sized.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: step.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(G.parchment)
                    .frame(width: 34, height: 34)
                    .background(G.stampRed, in: Circle())
                if let counter = step.counter {
                    Text(counter)
                        .font(G.sans(12, weight: .semibold))
                        .foregroundStyle(G.lightRoast)
                }
                Spacer()
                if step != .done {
                    Button("Skip tour", action: onSkip)
                        .font(G.sans(13))
                        .foregroundStyle(G.lightRoast)
                }
            }
            Text(step.title)
                .font(G.serif(22, weight: .bold))
                .foregroundStyle(G.darkRoast)
            Text(step.message)
                .font(G.sans(15))
                .foregroundStyle(G.darkRoast.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            GButton(step == .welcome ? "Show me around" : step == .done ? "Start exploring" : "Next",
                    icon: step == .done ? "map.fill" : "arrow.right", action: onNext)
                .padding(.top, 4)
        }
        .padding(20)
        .background(G.parchment)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.large))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
        .id(step)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
