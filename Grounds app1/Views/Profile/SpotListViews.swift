import SwiftUI

extension View {
    /// Asks for a list name, then creates the list (and runs `onCreated` with it).
    func newSpotListAlert(isPresented: Binding<Bool>, favorites: FavoritesStore,
                          onCreated: @escaping (SpotList) -> Void = { _ in }) -> some View {
        modifier(NewSpotListAlert(isPresented: isPresented, favorites: favorites, onCreated: onCreated))
    }
}

private struct NewSpotListAlert: ViewModifier {
    @Binding var isPresented: Bool
    let favorites: FavoritesStore
    let onCreated: (SpotList) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New list", isPresented: $isPresented) {
            TextField("Work-friendly, date spots…", text: $name)
            Button("Cancel", role: .cancel) { name = "" }
            Button("Create") {
                if let list = favorites.createList(named: name) { onCreated(list) }
                name = ""
            }
        } message: {
            Text("Group your saved spots however you like.")
        }
    }
}

/// Shop page: add this shop to one of your lists (Pro), or see Pro if you don't have it.
struct AddToListButton: View {
    let shop: CoffeeShop
    let isPremium: Bool
    let onNeedsPro: () -> Void
    @EnvironmentObject var favorites: FavoritesStore
    @State private var showNewList = false

    private var isInAnyList: Bool {
        favorites.lists.contains { $0.shopIDs.contains(shop.id) }
    }

    var body: some View {
        Group {
            if isPremium {
                Menu {
                    ForEach(favorites.lists) { list in
                        Button {
                            favorites.toggle(shop, inList: list.id)
                        } label: {
                            if favorites.isInList(shop.id, list.id) {
                                Label(list.name, systemImage: "checkmark")
                            } else {
                                Text(list.name)
                            }
                        }
                    }
                    Button("New list…", systemImage: "plus") { showNewList = true }
                } label: { icon }
            } else {
                Button(action: onNeedsPro) { icon }
            }
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .accessibilityLabel("Add to a list")
        .newSpotListAlert(isPresented: $showNewList, favorites: favorites) { list in
            favorites.toggle(shop, inList: list.id)
        }
    }

    private var icon: some View {
        Image(systemName: isInAnyList ? "list.bullet.circle.fill" : "list.bullet")
            .font(.system(size: 16))
            .foregroundStyle(isInAnyList ? G.stampRed : G.darkRoast)
            .frame(width: 20, height: 20)
            .padding(10)
            .background(.ultraThinMaterial, in: Circle())
    }
}

/// Profile: "All" plus one chip per list; long-press a list to rename or delete it.
struct SpotListChips: View {
    @Binding var selection: UUID?
    let isPremium: Bool
    let onNeedsPro: () -> Void
    @EnvironmentObject var favorites: FavoritesStore
    @State private var showNewList = false
    @State private var renaming: SpotList?
    @State private var renameText = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", selected: selection == nil) { selection = nil }
                ForEach(favorites.lists) { list in
                    chip(list.name, selected: selection == list.id) { selection = list.id }
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") { renameText = list.name; renaming = list }
                            Button("Delete list", systemImage: "trash", role: .destructive) {
                                if selection == list.id { selection = nil }
                                favorites.deleteList(list.id)
                            }
                        }
                }
                Button {
                    if isPremium { showNewList = true } else { onNeedsPro() }
                } label: {
                    Label("New list", systemImage: isPremium ? "plus" : "crown.fill")
                        .font(G.sans(13, weight: .medium))
                        .foregroundStyle(G.stampRed)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                }
                .buttonStyle(.pressable)
            }
        }
        .newSpotListAlert(isPresented: $showNewList, favorites: favorites) { selection = $0.id }
        .alert("Rename list", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("List name", text: $renameText)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") {
                if let list = renaming { favorites.rename(list.id, to: renameText) }
                renaming = nil
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(G.sans(13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? G.parchment : G.darkRoast)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(selected ? G.darkRoast : G.kraft, in: Capsule())
        }
        .buttonStyle(.pressable)
    }
}
