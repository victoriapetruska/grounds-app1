import SwiftUI
import StoreKit

struct SubscriptionView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @EnvironmentObject var store: SubscriptionManager
    @State private var selectedPlan: Plan = .annual
    @State private var isPurchasing = false
    @State private var showSuccess  = false

    enum Plan: String, CaseIterable {
        case monthly = "Monthly"
        case annual  = "Annual"

        var productID: String {
            switch self {
            case .monthly: return SubscriptionManager.monthlyID
            case .annual:  return SubscriptionManager.annualID
            }
        }
        /// "Save 42%" on the annual plan, worked out from the real store prices so it
        /// stays true if prices change (and hidden until they've loaded).
        func badge(in store: SubscriptionManager) -> String? {
            guard self == .annual,
                  let annual = store.products.first(where: { $0.id == SubscriptionManager.annualID }),
                  let monthly = store.products.first(where: { $0.id == SubscriptionManager.monthlyID }),
                  monthly.price > 0 else { return nil }
            let saving = 1 - (annual.price as NSDecimalNumber).doubleValue / ((monthly.price as NSDecimalNumber).doubleValue * 12)
            let percent = Int((saving * 100).rounded())
            return percent >= 5 ? "Save \(percent)%" : nil
        }

        /// "1 month" / "1 year", from the product itself.
        func length(in store: SubscriptionManager) -> String {
            guard let period = store.products.first(where: { $0.id == productID })?.subscription?.subscriptionPeriod else {
                return self == .annual ? "1 year" : "1 month"
            }
            let unit: String
            switch period.unit {
            case .day:   unit = "day"
            case .week:  unit = "week"
            case .month: unit = "month"
            case .year:  unit = "year"
            @unknown default: unit = "period"
            }
            return "\(period.value) \(unit)\(period.value == 1 ? "" : "s")"
        }

        func price(in store: SubscriptionManager) -> String {
            store.products.first { $0.id == productID }?.displayPrice ?? "—"
        }
        func perMonth(in store: SubscriptionManager) -> String {
            guard let product = store.products.first(where: { $0.id == productID }) else { return "—" }
            switch self {
            case .monthly: return "\(product.displayPrice)/mo"
            case .annual:
                let monthly = product.price / 12
                return monthly.formatted(product.priceFormatStyle) + "/mo"
            }
        }
    }

    // Only features that exist and work. Add a line here when (and only when) a new
    // Pro perk ships.
    let features: [(icon: String, title: String, subtitle: String)] = [
        ("photo.stack.fill",   "Every shop photo",      "See all of a shop's photos, not just the first 3"),
        ("photo.on.rectangle", "Photos on your reviews", "Add up to 3 photos when you review a shop"),
        ("list.bullet",        "Lists",                 "Sort saved spots into your own lists"),
        ("chart.bar.fill",     "Your coffee stats",     "New shops by month, your regular, your usual order"),
        ("app.badge.fill",     "App icons",             "Dark roast and stamp red Home Screen icons"),
    ]

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()

            if showSuccess {
                SuccessView { dismiss() }
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {

                        // ── Header ─────────────────────────────────────────────
                        ZStack(alignment: .topTrailing) {
                            VStack(spacing: 16) {
                                StampMark(symbol: "crown.fill", isSymbolName: true, size: 72, rotation: -6)

                                VStack(spacing: 8) {
                                    Text("Grounds Pro")
                                        .font(G.serif(26, weight: .bold))
                                        .foregroundStyle(G.darkRoast)
                                    Text("For people who really like coffee")
                                        .font(G.sans(15))
                                        .foregroundStyle(G.lightRoast)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 36)
                            .padding(.bottom, 28)

                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(G.lightRoast)
                                    .padding(8)
                                    .background(G.kraft)
                                    .clipShape(Circle())
                            }
                            .padding([.top, .trailing], 20)
                        }

                        // ── Plan picker ────────────────────────────────────────
                        HStack(spacing: 12) {
                            ForEach(Plan.allCases, id: \.self) { plan in
                                PlanCard(plan: plan, isSelected: selectedPlan == plan)
                                    .environmentObject(store)
                                    .onTapGesture { withAnimation(.spring(response: 0.3)) { selectedPlan = plan } }
                            }
                        }
                        .padding(.horizontal, 20)

                        // ── Features ───────────────────────────────────────────
                        VStack(spacing: 0) {
                            ForEach(features.indices, id: \.self) { i in
                                let f = features[i]
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(G.stampRed.opacity(0.12))
                                            .frame(width: 40, height: 40)
                                        Image(systemName: f.icon)
                                            .font(.system(size: 16))
                                            .foregroundStyle(G.stampRed)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.title)
                                            .font(G.sans(14, weight: .semibold))
                                            .foregroundStyle(G.darkRoast)
                                        Text(f.subtitle)
                                            .font(G.sans(12))
                                            .foregroundStyle(G.lightRoast)
                                    }
                                    Spacer()
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(G.sage)
                                        .font(.system(size: 18))
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 16)

                                if i < features.count - 1 {
                                    Divider().background(G.kraftLine).padding(.leading, 70)
                                }
                            }
                        }
                        .background(G.kraft)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        .padding(.horizontal, 20)
                        .padding(.top, 20)

                        // ── CTA ────────────────────────────────────────────────
                        VStack(spacing: 12) {
                            Button {
                                purchase()
                            } label: {
                                HStack(spacing: 8) {
                                    if isPurchasing {
                                        ProgressView().tint(G.parchment)
                                    } else {
                                        Image(systemName: "crown.fill")
                                        Text("Start \(selectedPlan.rawValue.lowercased()) plan")
                                            .fontWeight(.bold)
                                    }
                                }
                                .font(G.sans(16))
                                .foregroundStyle(G.parchment)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .background(G.stampRed)
                                .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                            }
                            .disabled(isPurchasing || store.products.isEmpty)

                            // Apple's required subscription terms (App Review guideline 3.1.2).
                            Text("Grounds Pro \(selectedPlan.rawValue): \(selectedPlan.price(in: store)) for \(selectedPlan.length(in: store)). Payment is charged to your Apple Account when you confirm your purchase. Your subscription renews automatically at the same price for another \(selectedPlan.length(in: store)) unless you cancel at least 24 hours before the end of the current period. You can manage or cancel it anytime in your iPhone's Settings, under your name › Subscriptions.")
                                .font(G.sans(11))
                                .foregroundStyle(G.lightRoast)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            if let error = store.errorMessage {
                                Text(error)
                                    .font(G.sans(11))
                                    .foregroundStyle(.red)
                                    .multilineTextAlignment(.center)
                            }

                            HStack(spacing: 16) {
                                Button("Restore purchases") { Task { await store.restorePurchases() } }
                                    .font(G.sans(12, weight: .medium))
                                    .foregroundStyle(G.darkRoast.opacity(0.75))
                                Text("·").foregroundStyle(G.lightRoast)
                                Button("Privacy policy") {
                                    if let url = URL(string: "https://joingrounds.app/privacy-policy.html") {
                                        openURL(url)
                                    }
                                }
                                    .font(G.sans(12, weight: .medium))
                                    .foregroundStyle(G.darkRoast.opacity(0.75))
                                Text("·").foregroundStyle(G.lightRoast)
                                Button("Terms of Use") {
                                    if let url = URL(string: "https://joingrounds.app/terms.html") {
                                        openURL(url)
                                    }
                                }
                                    .font(G.sans(12, weight: .medium))
                                    .foregroundStyle(G.darkRoast.opacity(0.75))
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 24)
                        .padding(.bottom, 40)
                    }
                }
            }
        }
        .task { if store.products.isEmpty { await store.loadProducts() } }
    }

    func purchase() {
        guard let product = store.products.first(where: { $0.id == selectedPlan.productID }) else { return }
        isPurchasing = true
        Task {
            let success = await store.purchase(product)
            isPurchasing = false
            if success {
                withAnimation { showSuccess = true }
            }
        }
    }
}

// MARK: - Plan Card
struct PlanCard: View {
    @EnvironmentObject var store: SubscriptionManager
    let plan: SubscriptionView.Plan
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 10) {
            if let badge = plan.badge(in: store) {
                Text(badge)
                    .font(G.mono(10)).fontWeight(.bold)
                    .foregroundStyle(G.parchment)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(G.stampRed)
                    .clipShape(Capsule())
            } else {
                Color.clear.frame(height: 22)
            }

            Text(plan.rawValue)
                .font(G.sans(15, weight: .semibold))
                .foregroundStyle(isSelected ? G.darkRoast : G.lightRoast)

            Text(plan.price(in: store))
                .font(G.serif(20, weight: .bold))
                .foregroundStyle(isSelected ? G.stampRed : G.lightRoast)

            Text(plan.perMonth(in: store))
                .font(G.mono(11))
                .foregroundStyle(isSelected ? G.darkRoast.opacity(0.7) : G.lightRoast.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(isSelected ? G.stampRed.opacity(0.08) : G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: G.Radius.card)
                .stroke(isSelected ? G.stampRed : G.kraftLine, lineWidth: isSelected ? 2 : 1)
        )
    }
}

// MARK: - Success View
struct SuccessView: View {
    let onDone: () -> Void
    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            StampMark(symbol: "crown.fill", isSymbolName: true, size: 90, rotation: -6)

            VStack(spacing: 10) {
                Text("Welcome to Pro")
                    .font(G.serif(26, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                Text("Thanks for supporting an indie coffee app.")
                    .font(G.sans(15))
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 8) {
                ForEach(["Every shop photo", "Photos on your reviews", "Lists, stats and app icons in Profile"], id: \.self) { perk in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(G.sage)
                        Text(perk).font(G.sans(14)).foregroundStyle(G.darkRoast.opacity(0.8))
                    }
                }
            }

            Spacer()
            GButton("Back to coffee", icon: "arrow.right") { onDone() }
                .padding(.horizontal, 40)
                .padding(.bottom, 40)
        }
        .padding(24)
    }
}
