import SwiftUI
import UIKit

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
        Button(action: share) {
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
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.success, trigger: social.invitesSentCount)
    }

    /// The system share sheet, which (unlike ShareLink) reports whether the link was
    /// actually sent, so it can count toward Founding Member.
    private func share() {
        let message = "Let's find good coffee together. Add me on Grounds: \(social.inviteURL(for: me).absoluteString)"
        let sheet = UIActivityViewController(activityItems: [InviteMessage(text: message)], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, completed, _, _ in
            guard completed, let activity, !Self.notSending.contains(activity) else { return }
            Task { @MainActor in social.recordInviteSent() }
        }
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }

    /// Finishing these doesn't send the link to anyone.
    private static let notSending: Set<UIActivity.ActivityType> = [
        .copyToPasteboard, .saveToCameraRoll, .addToReadingList, .print,
        .assignToContact, .markupAsPDF, .openInIBooks,
    ]
}

/// The invite text, with a subject line for Mail.
private final class InviteMessage: NSObject, UIActivityItemSource {
    let text: String
    init(text: String) { self.text = text }
    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }
    func activityViewController(_ controller: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { text }
    func activityViewController(_ controller: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        "Join me on Grounds"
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
                        if ok {
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            onAdded(); dismiss()
                        }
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
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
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

// MARK: - Founding Member

/// Five dots that fill as invited friends join.
struct InviteProgressDots: View {
    let filled: Int
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<SocialService.foundingMemberGoal, id: \.self) { i in
                Circle()
                    .fill(i < filled ? G.stampRed : G.kraft)
                    .overlay(Circle().stroke(i < filled ? G.stampRed : G.kraftLine, lineWidth: 1.5))
                    .frame(width: size, height: size)
            }
        }
    }
}

/// Shown once after sign-up. Encourages inviting 5 coffee lovers; always skippable
/// (a required invite gate risks App Store rejection under 3.2.2/5.1.1).
struct InviteGoalView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()

                ZStack {
                    Circle().stroke(G.stampRed, lineWidth: 3).frame(width: 104, height: 104)
                    Circle().stroke(G.stampRed.opacity(0.4), lineWidth: 1).frame(width: 92, height: 92)
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(G.stampRed)
                }

                Text("Invite 5 coffee lovers")
                    .font(G.serif(28, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                    .multilineTextAlignment(.center)

                Text("Grounds is better with your crew. Send your invite link to 5 friends and you'll earn the Founding Member badge on your profile.")
                    .font(G.sans(15))
                    .foregroundStyle(G.lightRoast)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                VStack(spacing: 8) {
                    InviteProgressDots(filled: social.invitesSentCount, size: 18)
                    Text("\(min(social.invitesSentCount, SocialService.foundingMemberGoal)) of \(SocialService.foundingMemberGoal) sent")
                        .font(G.mono(12))
                        .foregroundStyle(G.lightRoast)
                }
                .padding(.top, 6)

                Spacer()

                InviteFriendsCard()
                    .padding(.horizontal, 20)

                Button("Skip for now") {
                    social.markInvitePromptSeen()
                    dismiss()
                }
                .font(G.sans(15, weight: .medium))
                .foregroundStyle(G.lightRoast)
                .padding(.bottom, 24)
            }
        }
        .task { await social.fetchFriendsAndRequests(myID: auth.currentUser.id) }
        .onDisappear { social.markInvitePromptSeen() }
    }
}

/// Reminder card in Social → Friends until the badge is earned.
struct FoundingMemberProgressCard: View {
    @EnvironmentObject var social: SocialService

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Founding member")
                    .font(G.serif(17, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
                Spacer()
                Text("\(min(social.invitesSentCount, SocialService.foundingMemberGoal))/\(SocialService.foundingMemberGoal) sent")
                    .font(G.mono(11))
                    .foregroundStyle(G.stampRed)
            }
            InviteProgressDots(filled: social.invitesSentCount)
            Text("Send your invite link to 5 coffee lovers to earn the badge.")
                .font(G.sans(12))
                .foregroundStyle(G.lightRoast)
            InviteFriendsCard()
        }
        .padding(14)
        .background(G.parchment)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

/// Small stamp shown next to the name on Profile once earned.
struct FoundingMemberBadge: View {
    var body: some View {
        Label("Founding Member", systemImage: "seal.fill")
            .font(G.mono(10))
            .foregroundStyle(G.stampRed)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .overlay(Capsule().stroke(G.stampRed, lineWidth: 1))
    }
}
