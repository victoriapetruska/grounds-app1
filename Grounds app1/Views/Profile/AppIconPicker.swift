import SwiftUI
import UIKit

/// Grounds Pro: pick the Home Screen icon.
struct AppIconPicker: View {
    private struct Option: Identifiable {
        let name: String
        let iconName: String?      // nil = the default icon
        let preview: String
        var id: String { preview }
    }
    private let options = [
        Option(name: "Cream", iconName: nil, preview: "IconPreview-Default"),
        Option(name: "Dark roast", iconName: "AppIcon-DarkRoast", preview: "IconPreview-DarkRoast"),
        Option(name: "Stamp red", iconName: "AppIcon-Stamp", preview: "IconPreview-Stamp"),
    ]

    @Environment(\.dismiss) private var dismiss
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: G.Space.xl) {
                HStack(spacing: 16) {
                    ForEach(options) { option in
                        Button { choose(option) } label: {
                            VStack(spacing: 8) {
                                Image(option.preview)
                                    .resizable()
                                    .frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                                            .stroke(current == option.iconName ? G.stampRed : .clear, lineWidth: 3)
                                            .padding(-5)
                                    }
                                Text(option.name)
                                    .font(G.sans(13, weight: current == option.iconName ? .semibold : .regular))
                                    .foregroundStyle(G.darkRoast)
                            }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(current == option.iconName ? .isSelected : [])
                        .frame(maxWidth: .infinity)
                    }
                }
                if let errorText {
                    Text(errorText).font(G.sans(13)).foregroundStyle(G.stampRed)
                }
                Spacer()
            }
            .padding(24)
            .background(G.parchment)
            .navigationTitle("App icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sensoryFeedback(.selection, trigger: current)
    }

    private func choose(_ option: Option) {
        guard option.iconName != current, UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(option.iconName) { error in
            Task { @MainActor in
                if let error {
                    errorText = FriendlyError.message(error, couldnt: "change the icon")
                } else {
                    current = option.iconName
                    errorText = nil
                }
            }
        }
    }
}
