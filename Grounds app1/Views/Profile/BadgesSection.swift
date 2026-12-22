import SwiftUI

/// Profile: every badge, earned ones stamped in red, the rest with progress.
/// Tap one to see what it takes.
struct BadgesSection: View {
    let stats: CoffeeStats?
    let friends: Int
    var invitesJoined: Int = 0
    @State private var selected: GroundsBadge?

    private var earnedCount: Int {
        GroundsBadge.all.filter { $0.isEarned(stats: stats, friends: friends, invitesJoined: invitesJoined) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaperSectionHeader("Badges", subtitle: "\(earnedCount) of \(GroundsBadge.all.count)")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
                ForEach(GroundsBadge.all) { badge in
                    let earned = badge.isEarned(stats: stats, friends: friends, invitesJoined: invitesJoined)
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            selected = selected == badge ? nil : badge
                        }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(earned ? G.stampRed : G.kraft)
                                Circle()
                                    .strokeBorder(earned ? G.stampRed.opacity(0.35) : G.kraftLine,
                                                  style: StrokeStyle(lineWidth: 1.5, dash: earned ? [] : [3, 3]))
                                    .padding(earned ? -4 : 0)
                                Image(systemName: badge.icon)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(earned ? G.parchment : G.lightRoast.opacity(0.6))
                            }
                            .frame(width: 56, height: 56)
                            .rotationEffect(.degrees(earned ? -6 : 0))
                            Text(badge.name)
                                .font(G.sans(11, weight: earned ? .semibold : .regular))
                                .foregroundStyle(earned ? G.darkRoast : G.lightRoast)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(badge.name). \(badge.detail). \(earned ? "Earned" : "\(badge.progress(stats: stats, friends: friends, invitesJoined: invitesJoined)) of \(badge.goal)")")
                }
            }

            if let badge = selected {
                let earned = badge.isEarned(stats: stats, friends: friends, invitesJoined: invitesJoined)
                HStack(spacing: 10) {
                    Image(systemName: earned ? "checkmark.seal.fill" : "lock.fill")
                        .foregroundStyle(earned ? G.stampRed : G.lightRoast)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(badge.name).font(G.sans(14, weight: .semibold)).foregroundStyle(G.darkRoast)
                        Text(earned ? "\(badge.detail). Earned." :
                             "\(badge.detail). \(badge.progress(stats: stats, friends: friends, invitesJoined: invitesJoined)) of \(badge.goal) so far.")
                            .font(G.sans(13)).foregroundStyle(G.lightRoast)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(G.kraft)
                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
