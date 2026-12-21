import SwiftUI
import Charts

/// Grounds Pro: your coffee history, from your real check-ins.
struct CoffeeStatsView: View {
    let userID: String
    @EnvironmentObject var community: CommunityService
    @Environment(\.dismiss) private var dismiss
    @State private var stats: CoffeeStats?
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: G.Space.xl) {
                    if let stats {
                        content(stats)
                    } else if let loadError {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(loadError).font(G.sans(15)).foregroundStyle(G.darkRoast)
                            Button("Try again") { Task { await load() } }
                                .font(G.sans(15, weight: .semibold)).foregroundStyle(G.stampRed)
                        }
                    } else {
                        VStack(spacing: 10) {
                            ForEach(0..<4, id: \.self) { _ in SkeletonRow(thumbnail: 44, lines: 2) }
                        }
                    }
                }
                .padding(20)
            }
            .background(G.parchment)
            .navigationTitle("Your coffee stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task { await load() }
    }

    private func load() async {
        loadError = nil
        do {
            stats = try await community.coffeeStats(userID: userID)
        } catch {
            loadError = FriendlyError.message(error, couldnt: "load your stats")
        }
    }

    @ViewBuilder
    private func content(_ s: CoffeeStats) -> some View {
        if s.checkIns == 0 {
            VStack(alignment: .leading, spacing: 6) {
                Text("No check-ins yet").font(G.serif(20, weight: .semibold)).foregroundStyle(G.darkRoast)
                Text("Your stats fill in from your check-ins. Check in on your next coffee run.")
                    .font(G.sans(15)).foregroundStyle(G.lightRoast)
            }
        } else {
            // Headline numbers
            HStack(spacing: 12) {
                bigNumber(s.shopsVisited, s.shopsVisited == 1 ? "shop" : "shops")
                bigNumber(s.checkIns, s.checkIns == 1 ? "check-in" : "check-ins")
                bigNumber(s.longestStreak, "best streak")
            }

            // New shops per month
            VStack(alignment: .leading, spacing: 10) {
                PaperSectionHeader("New shops", subtitle: "last 6 months")
                Chart(s.newShopsByMonth) { m in
                    BarMark(
                        x: .value("Month", m.month, unit: .month),
                        y: .value("New shops", m.shops)
                    )
                    .foregroundStyle(G.stampRed)
                    .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(G.kraftLine)
                        AxisValueLabel()
                    }
                }
                .frame(height: 180)
                .padding(16)
                .background(G.kraft)
                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
            }

            // Habits: only the lines we have real data for
            VStack(alignment: .leading, spacing: 10) {
                PaperSectionHeader("Your habits")
                VStack(spacing: 1) {
                    if let spot = s.regularSpot {
                        fact("Your regular", "\(spot.name), \(spot.visits) visits")
                    }
                    if let drink = s.favoriteDrink {
                        fact("Usual order", drink)
                    }
                    if let day = s.busiestDay {
                        fact("Coffee day", day)
                    }
                    fact("Current streak", s.currentStreak == 1 ? "1 day" : "\(s.currentStreak) days")
                    fact("Photos shared", "\(s.photosShared)")
                }
                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
            }
        }
    }

    private func bigNumber(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(G.serif(34, weight: .bold)).foregroundStyle(G.darkRoast)
                .contentTransition(.numericText())
            Text(label).font(G.sans(13)).foregroundStyle(G.lightRoast)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(G.sans(15)).foregroundStyle(G.lightRoast)
            Spacer()
            Text(value).font(G.sans(15, weight: .semibold)).foregroundStyle(G.darkRoast)
                .multilineTextAlignment(.trailing)
        }
        .padding(14)
        .background(G.kraft)
    }
}

/// Profile entry point. Pro opens the stats; everyone else sees what Pro includes.
struct CoffeeStatsCard: View {
    let isPremium: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(G.parchment)
                    .frame(width: 44, height: 44)
                    .background(G.stampRed, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your coffee stats").font(G.sans(15, weight: .semibold)).foregroundStyle(G.darkRoast)
                    Text("New shops by month, your regular, your usual order")
                        .font(G.sans(13)).foregroundStyle(G.lightRoast)
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: isPremium ? "chevron.right" : "crown.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPremium ? G.lightRoast : G.stampRed)
            }
            .padding(14)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        }
        .buttonStyle(.pressable)
    }
}
