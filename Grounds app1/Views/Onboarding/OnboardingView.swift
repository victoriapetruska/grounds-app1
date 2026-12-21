import SwiftUI
import AuthenticationServices

/// First launch: one screen, not a carousel. The pin drops in, the promise is
/// stated once, and the only decision is signing in.
struct OnboardingView: View {
    @EnvironmentObject var auth: AuthService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pinLanded = false
    @State private var textShown = false

    private let points: [(icon: String, text: String)] = [
        ("cup.and.saucer.fill", "Independent shops only. No chains."),
        ("seal.fill",           "Check in to collect a stamp at every new spot."),
        ("person.2.fill",       "See which friend finds the most new places each week."),
    ]

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 24)

                // ── The mark: the same bean pin that sits on the map ──────────
                VStack(spacing: 6) {
                    GroundsPinMark()
                        .frame(width: 84 * GroundsPinShape.aspect, height: 84)
                        .offset(y: pinLanded || reduceMotion ? 0 : -60)
                        .opacity(pinLanded || reduceMotion ? 1 : 0)
                    Ellipse()
                        .fill(G.darkRoast.opacity(0.12))
                        .frame(width: pinLanded ? 30 : 10, height: 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)

                // ── The promise ──────────────────────────────────────────────
                VStack(alignment: .leading, spacing: 12) {
                    Text("grounds")
                        .font(G.serif(20, weight: .bold))
                        .foregroundStyle(G.stampRed)
                    Text("Find great\ncoffee.")
                        .font(G.serif(40, weight: .bold))
                        .foregroundStyle(G.darkRoast)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, G.Space.xl)

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(points.indices, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: points[i].icon)
                                .font(.system(size: 15))
                                .foregroundStyle(G.stampRed)
                                .frame(width: 22)
                            Text(points[i].text)
                                .font(G.sans(17))
                                .foregroundStyle(G.darkRoast.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, G.Space.xl)
                .opacity(textShown ? 1 : 0)
                .offset(y: textShown || reduceMotion ? 0 : 12)

                Spacer(minLength: 32)

                // ── The one decision ─────────────────────────────────────────
                VStack(spacing: 14) {
                    SignInWithAppleButton(.continue) { request in
                        request.requestedScopes = [.fullName]   // name only; Grounds never uses your email
                    } onCompletion: { result in
                        auth.handleSignInWithApple(result)
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))

                    if let error = auth.errorMessage {
                        Text(error)
                            .font(G.sans(13))
                            .foregroundStyle(G.stampRed)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }

                    Text("By continuing you agree to the [Terms](https://joingrounds.app/terms.html) and [Privacy Policy](https://joingrounds.app/privacy-policy.html).")
                        .font(G.sans(12))
                        .foregroundStyle(G.lightRoast)
                        .tint(G.darkRoast)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .opacity(textShown ? 1 : 0)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 20)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.15)) { pinLanded = true }
            withAnimation(.easeOut(duration: 0.5).delay(0.45)) { textShown = true }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pinLanded) { _, landed in landed }
    }
}

struct GroundsFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(G.sans(15))
            .foregroundStyle(G.darkRoast)
            .padding(14)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}
