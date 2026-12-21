import SwiftUI
import StoreKit

/// "Buy the developer a coffee": three one-time tips. Nothing is unlocked.
struct TipJarView: View {
    @StateObject private var jar = TipJar()
    @Environment(\.dismiss) private var dismiss

    private let icons = ["cup.and.saucer.fill", "mug.fill", "bag.fill"]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: G.Space.l) {
                if jar.thanked {
                    thanks
                } else {
                    Text("Grounds is made by one person, with no ads and no tracking. If it helped you find a good cup, you can buy me a coffee.")
                        .font(G.sans(15))
                        .foregroundStyle(G.darkRoast.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 8) {
                        if jar.isLoading && jar.tips.isEmpty {
                            ForEach(0..<3, id: \.self) { _ in SkeletonRow(thumbnail: 36, lines: 1) }
                        }
                        ForEach(Array(jar.tips.enumerated()), id: \.element.id) { i, tip in
                            Button { Task { await jar.buy(tip) } } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: icons[min(i, icons.count - 1)])
                                        .font(.system(size: 16))
                                        .foregroundStyle(G.stampRed)
                                        .frame(width: 36, height: 36)
                                        .background(G.parchment, in: Circle())
                                    Text(tip.displayName)
                                        .font(G.sans(16, weight: .medium))
                                        .foregroundStyle(G.darkRoast)
                                    Spacer()
                                    ZStack {
                                        Text(tip.displayPrice).opacity(jar.purchasingID == tip.id ? 0 : 1)
                                        if jar.purchasingID == tip.id { ProgressView().tint(G.parchment) }
                                    }
                                    .font(G.sans(15, weight: .semibold))
                                    .foregroundStyle(G.parchment)
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(G.stampRed, in: Capsule())
                                }
                                .padding(12)
                                .background(G.kraft)
                                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                            }
                            .buttonStyle(.pressable)
                            .disabled(jar.purchasingID != nil)
                        }
                    }

                    if let error = jar.errorMessage {
                        Text(error).font(G.sans(13)).foregroundStyle(G.stampRed)
                    }

                    Text("Tips are one-time purchases. They don't unlock anything.")
                        .font(G.sans(12))
                        .foregroundStyle(G.lightRoast)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(G.parchment)
            .navigationTitle("Tip jar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task { await jar.load() }
        .sensoryFeedback(.success, trigger: jar.thanked) { _, t in t }
    }

    private var thanks: some View {
        VStack(spacing: 16) {
            StampMark(symbol: "heart.fill", isSymbolName: true, size: 84, rotation: -8)
                .padding(.top, 12)
            Text("Thank you.")
                .font(G.serif(26, weight: .bold))
                .foregroundStyle(G.darkRoast)
            Text(jar.tipsGiven > 1
                 ? "That's \(jar.tipsGiven) coffees you've bought me. It genuinely keeps Grounds going."
                 : "It genuinely keeps Grounds going.")
                .font(G.sans(15))
                .foregroundStyle(G.lightRoast)
                .multilineTextAlignment(.center)
            GButton("Done") { dismiss() }
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }
}
