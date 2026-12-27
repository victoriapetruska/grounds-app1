import SwiftUI

// Offers and shop stories posted by verified owners through Grounds for Shops.

/// Small tag on a map pin when the shop has a live offer.
struct OfferPinBadge: View {
    var size: CGFloat = 17
    var body: some View {
        Image(systemName: "tag.fill")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(G.stampRed)
            .frame(width: size, height: size)
            .background(Circle().fill(G.parchment))
            .overlay(Circle().stroke(G.stampRed, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
    }
}

/// "Offer" label in list rows.
struct OfferChip: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "tag.fill").font(.system(size: 9, weight: .bold))
            Text("Offer").font(G.sans(11, weight: .semibold))
        }
        .foregroundStyle(G.parchment)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(G.stampRed))
        .accessibilityLabel("Has an offer")
    }
}

/// An offer on the shop page: a dashed "coupon" with Show at counter.
struct ShopOfferCard: View {
    let offer: ShopOffer
    let onShow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Text("OFFER")
                    .font(G.sans(10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(G.stampRed)
                    .frame(width: 50, height: 50)
                    .overlay(Circle().stroke(G.stampRed, lineWidth: 2))
                    .rotationEffect(.degrees(-8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(offer.title)
                        .font(G.serif(18, weight: .bold))
                        .foregroundStyle(G.darkRoast)
                        .fixedSize(horizontal: false, vertical: true)
                    if !offer.details.isEmpty {
                        Text(offer.details)
                            .font(G.sans(13))
                            .foregroundStyle(G.darkRoast.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Until \(offer.endsAt.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(G.mono(11))
                        .foregroundStyle(G.lightRoast)
                }
                Spacer(minLength: 0)
            }
            GButton("Show at counter", icon: "qrcode.viewfinder", style: .outline, action: onShow)
        }
        .padding(14)
        .background(G.parchment)
        .overlay(
            RoundedRectangle(cornerRadius: G.Radius.card)
                .strokeBorder(G.stampRed, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        )
        .accessibilityElement(children: .contain)
    }
}

/// The owner's description, specialties and links.
struct OwnerStoryCard: View {
    let profile: OwnerShopProfile
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(G.sage)
                Text("From the shop")
                    .font(G.sans(13, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("From the shop, verified owner")

            if !profile.description.isEmpty {
                Text(profile.description)
                    .font(G.sans(14))
                    .foregroundStyle(G.darkRoast.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !profile.specialties.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(profile.specialties, id: \.self) { TagChip(label: $0) }
                    }
                }
            }
            if profile.websiteURL != nil || profile.instagramURL != nil {
                HStack(spacing: 16) {
                    if let url = profile.websiteURL {
                        Button { openURL(url) } label: {
                            Label("Website", systemImage: "safari")
                        }
                    }
                    if let url = profile.instagramURL {
                        Button { openURL(url) } label: {
                            Label("@\(profile.instagram)", systemImage: "camera")
                        }
                    }
                }
                .font(G.sans(13, weight: .medium))
                .foregroundStyle(G.stampRed)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

/// Full-screen offer to show the barista. The ticking clock and moving stamp
/// show it's the live app, not a screenshot.
struct OfferRedeemView: View {
    let offer: ShopOffer
    let shopName: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = false

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                Text(shopName.uppercased())
                    .font(G.sans(13, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)

                ZStack {
                    Circle()
                        .strokeBorder(G.stampRed, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .frame(width: 150, height: 150)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                    VStack(spacing: 2) {
                        Image("GroundsLogo").resizable().scaledToFit().frame(width: 30)
                        Text("OFFER").font(G.sans(13, weight: .bold)).tracking(1.5).foregroundStyle(G.stampRed)
                    }
                }
                .accessibilityHidden(true)

                Text(offer.title)
                    .font(G.serif(32, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 24)
                if !offer.details.isEmpty {
                    Text(offer.details)
                        .font(G.sans(16))
                        .foregroundStyle(G.darkRoast.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 4) {
                        Text(context.date.formatted(.dateTime.hour().minute().second()))
                            .font(G.mono(28))
                            .foregroundStyle(G.darkRoast)
                            .monospacedDigit()
                        Text("\(context.date.formatted(.dateTime.weekday(.wide).month().day())) · valid until \(offer.endsAt.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(G.sans(13))
                            .foregroundStyle(G.lightRoast)
                    }
                }
                Spacer()
                Text("Show this screen to the barista")
                    .font(G.sans(14, weight: .medium))
                    .foregroundStyle(G.darkRoast)
                GButton("Done", style: .gold) { dismiss() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
            }
        }
        .onAppear {
            // The ticking clock already proves it's live; skip the spin for Reduce Motion.
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) { spin = true }
        }
        .sensoryFeedback(.success, trigger: spin) { _, on in on }
    }
}
