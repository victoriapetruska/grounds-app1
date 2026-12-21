import SwiftUI

// MARK: - Grounds Design System

struct G {

    // ── Colors ────────────────────────────────────────────────────────────────
    static let espresso  = Color(hex: "140800")
    static let roast     = Color(hex: "2A1208")
    static let brown     = Color(hex: "5C2E0E")
    static let caramel   = Color(hex: "C4793A")
    static let latte     = Color(hex: "C9956A")
    static let cream     = Color(hex: "F5E6D3")
    static let foam      = Color(hex: "FFF9F4")
    static let gold      = Color(hex: "D4A853")
    static let sage      = Color(hex: "4A7C59")
    static let surface   = Color(hex: "1E0D05")
    static let surface2  = Color(hex: "271508")
    static let border    = Color(hex: "3D2010")
    static let muted     = Color(hex: "8B6050")

    // ── Paper palette (Profile / League / Explore redesign) ─────────────────────
    // Additive only — the tokens above stay untouched so screens not yet migrated
    // (Battles, ShopDetail, Subscription, Onboarding) keep working unchanged.
    static let parchment  = Color(hex: "F4EAD8")   // primary background — unbleached paper
    static let kraft       = Color(hex: "E4D4B8")   // card surface — deeper bag-paper tone
    static let kraftLine   = Color(hex: "CBB690")   // borders/dividers on kraft
    static let lightRoast  = Color(hex: "B08D5F")   // secondary text, tan accents
    static let darkRoast   = Color(hex: "2B1B12")   // primary text, high-contrast surfaces
    static let stampRed    = Color(hex: "A63D2C")   // the single confident accent — ink-stamp red

    // ── Gradients ─────────────────────────────────────────────────────────────
    static let bg = LinearGradient(
        colors: [espresso, roast],
        startPoint: .top, endPoint: .bottom
    )
    static let card = LinearGradient(
        colors: [surface, surface2],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let gold2 = LinearGradient(
        colors: [Color(hex: "C49030"), Color(hex: "F0C96B"), Color(hex: "C49030")],
        startPoint: .leading, endPoint: .trailing
    )
    static let caramelGrad = LinearGradient(
        colors: [caramel, Color(hex: "E8945A")],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    // ── Type scale ────────────────────────────────────────────────────────────
    // Every font helper snaps the requested size to one of Apple's text styles, so
    // the whole app shares one small, consistent scale (instead of 21 ad-hoc sizes)
    // and follows the iPhone's text-size setting (Dynamic Type).
    //   11 caption2 · 12 caption · 13 footnote · 15 subheadline · 16 callout
    //   17 body · 20 title3 · 22 title2 · 28 title · 34 largeTitle
    static func textStyle(for size: CGFloat) -> Font.TextStyle {
        switch size {
        case ..<11.5: return .caption2
        case ..<12.5: return .caption
        case ..<13.5: return .footnote
        case ..<15.5: return .subheadline
        case ..<16.5: return .callout
        case ..<18.5: return .body
        case ..<21:   return .title3
        case ..<25:   return .title2
        case ..<31:   return .title
        default:      return .largeTitle
        }
    }

    // ── Shape & spacing ───────────────────────────────────────────────────────
    enum Radius {
        static let small: CGFloat = 10   // thumbnails, chips, inputs
        static let card: CGFloat  = 14   // cards, rows, buttons
        static let large: CGFloat = 20   // hero blocks, sheets
    }
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat  = 8
        static let m: CGFloat  = 12
        static let l: CGFloat  = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // ── Typography ────────────────────────────────────────────────────────────
    static func title(_ size: CGFloat = 28) -> Font {
        .system(textStyle(for: size), design: .rounded, weight: .bold)
    }
    static func body(_ size: CGFloat = 15) -> Font {
        .system(textStyle(for: size), design: .rounded, weight: .regular)
    }
    static func label(_ size: CGFloat = 12) -> Font {
        .system(textStyle(for: size), design: .rounded, weight: .semibold)
    }
    static func mono(_ size: CGFloat = 13) -> Font {
        .system(textStyle(for: size), design: .monospaced, weight: .medium)
    }

    // ── Paper typography (Profile / League / Explore redesign) ──────────────────
    // .serif resolves to New York on iOS — a real display face with texture, no
    // font bundling needed. .default (not .rounded) is the deliberate break from
    // the "generic habit-tracker" rounded sans used everywhere else in the app.
    static func serif(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(textStyle(for: size), design: .serif, weight: weight)
    }
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(textStyle(for: size), design: .default, weight: weight)
    }
    /// Exact size that never scales — only for text inside fixed-size shapes
    /// (stamp marks, avatar initials), where growing would overflow the shape.
    static func serifFixed(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

extension Color {
    init(hex: String) {
        let scanner = Scanner(string: hex)
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        self.init(
            red:   Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8)  & 0xFF) / 255,
            blue:  Double( rgb        & 0xFF) / 255
        )
    }
}

// MARK: - Reusable UI Components

/// GCard and PaperCard have converged (all screens are on the paper palette now) —
/// PaperCard is kept as the canonical name; GCard forwards to it for source compat.
struct PaperCard<Content: View>: View {
    let content: Content
    var padding: CGFloat = 16
    init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }
    var body: some View {
        content
            .padding(padding)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

typealias GCard = PaperCard

/// The signature element: a hand-stamped ink mark standing in for one real check-in
/// or visited shop — a rotated double ring in Stamp Red, never a locked/greyed icon.
/// `symbol` is either a single letter (shop initial) rendered in the serif display
/// face, or an SF Symbol name when `isSymbolName` is true.
struct StampMark: View {
    let symbol: String
    var isSymbolName: Bool = false
    var size: CGFloat = 54
    var rotation: Double = -8

    var body: some View {
        ZStack {
            Circle()
                .stroke(G.stampRed, lineWidth: 2.5)
                .frame(width: size, height: size)
            Circle()
                .stroke(G.stampRed.opacity(0.35), lineWidth: 1)
                .frame(width: size - 9, height: size - 9)
            if isSymbolName {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.32, weight: .semibold))
            } else {
                Text(symbol)
                    .font(G.serifFixed(size * 0.34, weight: .bold))
            }
        }
        .foregroundStyle(G.stampRed)
        .rotationEffect(.degrees(rotation))
    }
}

struct GButton: View {
    let title: String
    var icon: String? = nil
    var style: ButtonStyle = .gold
    let action: () -> Void

    enum ButtonStyle { case gold, outline, ghost }

    init(_ title: String, icon: String? = nil, style: ButtonStyle = .gold, action: @escaping () -> Void) {
        self.title  = title
        self.icon   = icon
        self.style  = style
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 16, weight: .semibold)) }
                Text(title).font(G.sans(16, weight: .semibold))
            }
            .foregroundStyle(style == .gold ? G.parchment : G.darkRoast)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background {
                switch style {
                case .gold:    RoundedRectangle(cornerRadius: G.Radius.card).fill(G.stampRed)
                case .outline: RoundedRectangle(cornerRadius: G.Radius.card).stroke(G.stampRed, lineWidth: 1.5)
                case .ghost:   Color.clear
                }
            }
        }
        .buttonStyle(.pressable)
    }
}

struct StarRow: View {
    let rating: Double
    var size: CGFloat = 13
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: Double(i) <= rating ? "star.fill"
                      : Double(i) - 0.5 <= rating ? "star.leadinghalf.filled" : "star")
                .font(.system(size: size))
                .foregroundStyle(G.stampRed)
            }
            Text(String(format: "%.1f", rating))
                .font(G.mono(size))
                .foregroundStyle(G.darkRoast)
                .padding(.leading, 2)
        }
    }
}

struct TagChip: View {
    let label: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10)) }
            Text(label).font(G.sans(11, weight: .medium))
        }
        .foregroundStyle(G.darkRoast)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(G.kraft)
        .clipShape(Capsule())
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(G.parchment)
            Text(String(name.prefix(1)).uppercased())
                .font(G.serifFixed(size * 0.4, weight: .bold))
                .foregroundStyle(G.darkRoast)
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(G.kraftLine, lineWidth: 1))
    }
}

// MARK: - Loading skeletons

/// A soft highlight that sweeps across placeholder content while it loads.
/// Holds still when the person has Reduce Motion on.
struct Shimmer: ViewModifier {
    @State private var x: CGFloat = -0.6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.32), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.6)
                            .offset(x: x * geo.size.width)
                    }
                    .allowsHitTesting(false)
                    .onAppear {
                        withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                            x = 1.2
                        }
                    }
                }
            }
            .clipped()
            .accessibilityLabel("Loading")
    }
}

extension View {
    func shimmering() -> some View { modifier(Shimmer()) }
}

/// One grey-tan bar standing in for a line of text or an image while it loads.
struct SkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 12
    var radius: CGFloat = 4
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(G.kraftLine.opacity(0.5))
            .frame(width: width, height: height)
    }
}

/// Placeholder shaped like a list row (thumbnail + two or three lines).
struct SkeletonRow: View {
    var thumbnail: CGFloat = 60
    var lines: Int = 3
    var body: some View {
        HStack(spacing: G.Space.m) {
            SkeletonBlock(width: thumbnail, height: thumbnail, radius: G.Radius.small)
            VStack(alignment: .leading, spacing: G.Space.s) {
                SkeletonBlock(width: 150, height: 14)
                if lines > 1 { SkeletonBlock(width: 110, height: 10) }
                if lines > 2 { SkeletonBlock(width: 190, height: 10) }
            }
            Spacer(minLength: 0)
        }
        .padding(G.Space.m)
        .background(G.kraft)
        .shimmering()
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

// MARK: - Press feedback

/// Buttons sink slightly while held, so every tap visibly lands.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}
