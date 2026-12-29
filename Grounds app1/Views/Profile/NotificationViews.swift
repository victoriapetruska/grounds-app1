import SwiftUI
import UIKit

/// Profile › Notifications: one switch per kind.
struct NotificationSettingsView: View {
    @EnvironmentObject var notifications: NotificationManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: G.Space.l) {
                    switch notifications.status {
                    case .denied:
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Notifications are off for Grounds in your iPhone's Settings.")
                                .font(G.sans(15)).foregroundStyle(G.darkRoast)
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            }
                            .font(G.sans(15, weight: .semibold)).foregroundStyle(G.stampRed)
                        }
                        .padding(16)
                        .background(G.kraft)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                    case .notDetermined:
                        GButton("Turn on notifications", icon: "bell.fill") {
                            Task { await notifications.requestPermission() }
                        }
                    default:
                        EmptyView()
                    }

                    VStack(spacing: 1) {
                        ForEach(NotificationManager.Kind.allCases) { kind in
                            Toggle(isOn: Binding(
                                get: { notifications.enabled.contains(kind) },
                                set: { on in
                                    if on && notifications.status == .notDetermined {
                                        Task { await notifications.requestPermission() }
                                    } else {
                                        notifications.set(kind, on: on)
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.title).font(G.sans(15)).foregroundStyle(G.darkRoast)
                                    Text(kind.detail).font(G.sans(13)).foregroundStyle(G.lightRoast)
                                }
                            }
                            .tint(G.stampRed)
                            .padding(14)
                            .background(G.kraft)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                    .disabled(notifications.status == .denied)
                    .opacity(notifications.status == .denied ? 0.5 : 1)

                    Text("Friends and battles alerts come when they happen. Other reminders come at most once a day. Nearby alerts use your location only to notice when you arrive near a shop; your location never leaves your phone.")
                        .font(G.sans(12))
                        .foregroundStyle(G.lightRoast)
                }
                .padding(20)
            }
            .background(G.parchment)
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task { await notifications.updateStatus() }
    }
}

/// Shown once after the tour and invite screen: what Grounds would send, then
/// iOS's own permission prompt only if the person wants them.
struct NotificationPromptView: View {
    @EnvironmentObject var notifications: NotificationManager
    @Environment(\.dismiss) private var dismiss

    private let examples: [(icon: String, text: String)] = [
        ("person.2.fill", "Sam sent you a friend request"),
        ("trophy.fill", "Sam challenged you to a coffee battle"),
        ("location.fill", "A great shop you haven't tried is a few minutes away"),
        ("flame.fill", "Your streak ends tonight"),
        ("heart.fill", "Still thinking about that spot you saved?"),
        ("flag.checkered", "Brew League resets tomorrow"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: G.Space.l) {
            StampMark(symbol: "bell.fill", isSymbolName: true, size: 64, rotation: -6)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 6) {
                Text("Want a nudge now and then?")
                    .font(G.serif(24, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                Text("Reminders at most once a day, alerts when friends act, and you can turn any of them off in Profile.")
                    .font(G.sans(15))
                    .foregroundStyle(G.lightRoast)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(examples, id: \.text) { e in
                    HStack(spacing: 12) {
                        Image(systemName: e.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(G.stampRed)
                            .frame(width: 28)
                        Text(e.text).font(G.sans(15)).foregroundStyle(G.darkRoast)
                    }
                }
            }
            Spacer(minLength: 0)
            GButton("Turn on notifications", icon: "bell.fill") {
                Task {
                    await notifications.requestPermission()
                    dismiss()
                }
            }
            Button("Not now") {
                UserDefaults.standard.set(true, forKey: NotificationManager.promptSeenKey)
                dismiss()
            }
            .font(G.sans(15))
            .foregroundStyle(G.lightRoast)
            .frame(maxWidth: .infinity)
        }
        .padding(24)
        .background(G.parchment)
        .interactiveDismissDisabled()
    }
}
