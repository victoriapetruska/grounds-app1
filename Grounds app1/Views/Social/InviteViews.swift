import SwiftUI

/// "Invite friends" card: shares a link that opens Grounds and makes the recipient
/// your friend in one tap (see SocialService.acceptInvite).
struct InviteFriendsCard: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService

    private var me: GroundsUserProfile {
        GroundsUserProfile(id: auth.currentUser.id, username: auth.currentUser.username,
                           name: auth.currentUser.name, bio: auth.currentUser.bio)
    }

    var body: some View {
        ShareLink(
            item: social.inviteURL(for: me),
            subject: Text("Join me on Grounds"),
            message: Text("Let's find good coffee together. Add me on Grounds:")
        ) {
            HStack(spacing: 12) {
                Image(systemName: "envelope.open.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(G.parchment)
                    .frame(width: 40, height: 40)
                    .background(G.stampRed)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Invite friends")
                        .font(G.sans(15, weight: .semibold))
                        .foregroundStyle(G.darkRoast)
                    Text("Send a link. They tap it, you're friends.")
                        .font(G.sans(12))
                        .foregroundStyle(G.lightRoast)
                }
                Spacer()
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
            }
            .padding(14)
            .background(G.kraft)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(G.kraftLine, lineWidth: 1))
        }
    }
}

/// Shown when the app is opened from someone's invite link.
struct InviteAcceptView: View {
    let inviter: GroundsUserProfile
    var onAdded: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService
    @State private var isAdding = false

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(G.kraft)
                    Text(String(inviter.name.prefix(1)).uppercased())
                        .font(G.serif(30, weight: .bold))
                        .foregroundStyle(G.darkRoast)
                }
                .frame(width: 76, height: 76)
                .overlay(Circle().stroke(G.stampRed, lineWidth: 2))
                .padding(.top, 28)

                Text("\(inviter.name) invited you")
                    .font(G.serif(22, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                    .multilineTextAlignment(.center)
                if !inviter.username.isEmpty {
                    Text("@\(inviter.username)")
                        .font(G.mono(12))
                        .foregroundStyle(G.lightRoast)
                }
                Text("Add each other to compare streaks, climb the Brew League, and challenge each other to Battles.")
                    .font(G.sans(13))
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                if let error = social.errorMessage {
                    Text(error).font(G.sans(11)).foregroundStyle(G.stampRed)
                        .multilineTextAlignment(.center).padding(.horizontal, 24)
                }

                Spacer()

                Button {
                    isAdding = true
                    let me = GroundsUserProfile(id: auth.currentUser.id, username: auth.currentUser.username,
                                                name: auth.currentUser.name, bio: auth.currentUser.bio)
                    Task {
                        let ok = await social.acceptInvite(from: inviter, me: me)
                        isAdding = false
                        if ok { onAdded(); dismiss() }
                    }
                } label: {
                    Group {
                        if isAdding { ProgressView().tint(G.parchment) }
                        else { Text("Add \(inviter.name.split(separator: " ").first.map(String.init) ?? "friend")") }
                    }
                    .font(G.sans(16, weight: .semibold))
                    .foregroundStyle(G.parchment)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(G.stampRed)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(isAdding)
                .padding(.horizontal, 20)

                Button("Not now") {
                    social.pendingInvite = nil
                    dismiss()
                }
                .font(G.sans(14, weight: .medium))
                .foregroundStyle(G.lightRoast)
                .padding(.bottom, 16)
            }
        }
    }
}
