import SwiftUI

struct SocialTabView: View {
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService
    @State private var tab = 0
    @State private var showAddFriend = false
    @State private var debugFriend: GroundsUserProfile?
    @Environment(\.tourFocus) private var tourFocus

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()

            VStack(spacing: 0) {

                // ── Header ────────────────────────────────────────────────────
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Brew League")
                            .font(G.serif(24, weight: .bold))
                            .foregroundStyle(G.darkRoast)
                        Text("This week's coffee bragging rights")
                            .font(G.sans(11))
                            .foregroundStyle(G.lightRoast)
                    }
                    Spacer()
                    Button { showAddFriend = true } label: {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 20))
                            .foregroundStyle(G.stampRed)
                            .padding(10)
                            .background(G.kraft)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(G.kraftLine, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 14)

                // ── Section switcher ──────────────────────────────────────────
                SocialSegmentedControl(titles: ["Rankings", "Battles", "Friends"], selection: $tab)
                    .tourAnchor("social.segments")
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                .background(G.parchment)
                .sensoryFeedback(.selection, trigger: tab)

                // ── Tab Content ───────────────────────────────────────────────
                ZStack {
                    switch tab {
                    case 0: BrewLeagueView()
                    case 1: BattlesView()
                    default: FriendsSection()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showAddFriend) { AddFriendView() }
        .sheet(item: $debugFriend) { FriendProfileView(profile: $0) }
        #if DEBUG
        // Testing: -debugFriendProfile YES opens a sample friend's profile.
        .task {
            if UserDefaults.standard.bool(forKey: "debugFriendProfile") {
                debugFriend = FriendProfileView.debugProfile
            }
        }
        #endif
        .task { await social.fetchFriendsAndRequests(myID: auth.currentUser.id) }
        .task(id: tourFocus) {
            if tourFocus == "social.segments" {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { tab = 1 }
            }
        }
    }
}

// MARK: - Tab Button

/// Slim text segments with a sliding highlight, in place of four icon tiles.
struct SocialSegmentedControl: View {
    let titles: [String]
    @Binding var selection: Int
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(titles.indices, id: \.self) { i in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = i }
                } label: {
                    Text(titles[i])
                        .font(G.sans(15, weight: selection == i ? .semibold : .regular))
                        .foregroundStyle(selection == i ? G.parchment : G.darkRoast.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if selection == i {
                                Capsule().fill(G.darkRoast)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == i ? .isSelected : [])
            }
        }
        .padding(4)
        .background(G.kraft)
        .clipShape(Capsule())
    }
}

// MARK: - Friends Tab

struct FriendsSection: View {
    @EnvironmentObject var social: SocialService
    @EnvironmentObject var community: CommunityService
    @State private var openFriend: GroundsUserProfile?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 10) {
                if !social.isFoundingMember {
                    FoundingMemberProgressCard()
                        .padding(.bottom, 6)
                }

                if !social.incomingRequests.isEmpty {
                    Text("Friend requests")
                        .font(G.serif(20, weight: .semibold)).foregroundStyle(G.darkRoast)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(social.incomingRequests) { request in
                        FriendRequestRow(request: request)
                    }
                    Text("Friends")
                        .font(G.serif(20, weight: .semibold)).foregroundStyle(G.darkRoast)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }

                if social.friends.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No friends yet")
                            .font(G.serif(20, weight: .semibold)).foregroundStyle(G.darkRoast)
                        Text(social.isFoundingMember
                             ? "Tap the person icon at the top to find people by username."
                             : "Send an invite link above, or tap the person icon at the top to find people by username.")
                            .font(G.sans(15)).foregroundStyle(G.lightRoast)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                } else {
                    ForEach(social.friends) { friend in
                        Button { openFriend = friend } label: {
                            FriendRow(profile: friend, entry: community.leaderboard.first(where: { $0.id == friend.id }))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityHint("Opens \(friend.name)'s profile")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 100)
        }
        .task { await community.fetchLeaderboard() }
        .sheet(item: $openFriend) { FriendProfileView(profile: $0) }
    }
}

struct FriendRequestRow: View {
    @EnvironmentObject var social: SocialService
    let request: FriendRequestRecord
    @State private var responded = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(G.parchment)
                Text(String(request.fromUserName.prefix(1)).uppercased())
                    .font(G.serif(15, weight: .bold)).foregroundStyle(G.darkRoast)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(request.fromUserName).font(G.sans(14, weight: .semibold)).foregroundStyle(G.darkRoast)
                Text("@\(request.fromUsername)").font(G.mono(11)).foregroundStyle(G.lightRoast)
            }
            Spacer()
            if responded {
                Text("Done").font(G.sans(12, weight: .medium)).foregroundStyle(G.sage)
            } else {
                Button {
                    responded = true
                    Task { await social.respondToFriendRequest(request, accept: false) }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(G.lightRoast).padding(8).background(G.parchment).clipShape(Circle())
                }
                Button {
                    responded = true
                    Task { await social.respondToFriendRequest(request, accept: true) }
                } label: {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(G.parchment).padding(8).background(G.stampRed).clipShape(Circle())
                }
            }
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: G.Radius.card).stroke(G.stampRed.opacity(0.35), lineWidth: 1))
    }
}

struct FriendRow: View {
    let profile: GroundsUserProfile
    let entry: CommunityLeaderboardEntry?

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(G.parchment)
                    Text(String(profile.name.prefix(1)).uppercased())
                        .font(G.serif(18, weight: .bold)).foregroundStyle(G.darkRoast)
                }
                .frame(width: 48, height: 48)
                .overlay(Circle().stroke(G.kraftLine, lineWidth: 1))

                if let streak = entry?.currentStreak, streak >= 3 {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(G.stampRed)
                        .background(Circle().fill(G.kraft).frame(width: 18, height: 18))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(profile.name).font(G.sans(15, weight: .semibold)).foregroundStyle(G.darkRoast)
                Text("@\(profile.username)").font(G.mono(12)).foregroundStyle(G.lightRoast)
                HStack(spacing: 10) {
                    Label("\(entry?.weeklyShopsVisited ?? 0) this week", systemImage: "map.fill")
                    if let streak = entry?.currentStreak, streak > 0 {
                        Label("\(streak)d streak", systemImage: "flame.fill")
                            .foregroundStyle(G.stampRed)
                    }
                }
                .font(G.sans(10, weight: .medium))
                .foregroundStyle(G.lightRoast)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(G.lightRoast)
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
        .contentShape(Rectangle())
    }
}

// MARK: - Activity Tab

/// One "Sam checked in at Devoción" line, used in the League's recent check-ins.
struct CommunityCheckInRow: View {
    let checkIn: CommunityCheckIn
    var body: some View {
        HStack(spacing: 12) {
            if let url = checkIn.photoURL {
                CachedAsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Circle().fill(G.kraftLine)
                    }
                }
                .frame(width: 42, height: 42)
                .clipShape(Circle())
            } else {
                AvatarView(name: checkIn.userName, size: 42)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("\(Text(checkIn.userName).fontWeight(.semibold)) checked in at \(Text(checkIn.shopName).fontWeight(.semibold))")
                    .font(G.sans(13)).foregroundStyle(G.darkRoast).lineLimit(2)
                if let caption = checkIn.caption, !caption.isEmpty {
                    Text(caption)
                        .font(G.sans(12)).foregroundStyle(G.lightRoast).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text(checkIn.timestamp.formatted(.relative(presentation: .named)))
                .font(G.sans(12)).foregroundStyle(G.lightRoast)
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

// MARK: - Helpers

struct AddFriendView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var social: SocialService
    @State private var search = ""
    @State private var sending: Set<String> = []
    @State private var searchedFor = ""   // the query the current results answer

    var body: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Find friends").font(G.serif(22, weight: .bold)).foregroundStyle(G.darkRoast).padding(.top, 20)

                InviteFriendsCard()
                    .padding(.horizontal, 20)

                Text("Or search by username")
                    .font(G.sans(13, weight: .semibold))
                    .foregroundStyle(G.lightRoast)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                TextField("Search by @username", text: $search)
                    .font(G.sans(15))
                    .foregroundStyle(G.darkRoast)
                    .padding(14)
                    .background(G.kraft)
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 20)
                    .autocorrectionDisabled()
                    // Waits for a pause in typing; a new keystroke cancels the old search.
                    .task(id: search) {
                        try? await Task.sleep(for: .milliseconds(300))
                        guard !Task.isCancelled else { return }
                        let query = search
                        await social.searchUsers(query: query, excludingUserID: auth.currentUser.id)
                        if !Task.isCancelled { searchedFor = query }
                    }

                if let error = social.errorMessage {
                    Text(error).font(G.sans(11)).foregroundStyle(.red).padding(.horizontal, 20)
                }

                // Only after the search for what's typed has come back, not while it's running.
                if searchedFor == search && social.errorMessage == nil,
                   search.trimmingCharacters(in: CharacterSet(charactersIn: "@ ")).count >= 2,
                   social.searchResults.isEmpty {
                    Text("No one with that username yet.").font(G.sans(13)).foregroundStyle(G.lightRoast)
                }

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(social.searchResults) { result in
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(G.parchment)
                                    Text(String(result.name.prefix(1)).uppercased())
                                        .font(G.serif(15, weight: .bold)).foregroundStyle(G.darkRoast)
                                }
                                .frame(width: 40, height: 40)
                                .overlay(Circle().stroke(G.kraftLine, lineWidth: 1))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.name).font(G.sans(14, weight: .semibold)).foregroundStyle(G.darkRoast)
                                    Text("@\(result.username)").font(G.mono(11)).foregroundStyle(G.lightRoast)
                                }
                                Spacer()
                                friendButton(for: result)
                            }
                            .padding(12)
                            .background(G.kraft)
                            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        }
                    }
                    .padding(.horizontal, 20)
                }

                Spacer()
                Button { dismiss() } label: {
                    Text("Done")
                        .font(G.sans(16, weight: .semibold))
                        .foregroundStyle(G.parchment)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(G.stampRed)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 40)
            }
        }
        .presentationDetents([.large])
        // Fresh friends and requests, so search shows where you stand with each person.
        .task { await social.fetchFriendsAndRequests(myID: auth.currentUser.id) }
    }

    @ViewBuilder
    private func friendButton(for person: GroundsUserProfile) -> some View {
        if sending.contains(person.id) {
            ProgressView().controlSize(.small).tint(G.stampRed)
        } else {
            switch social.friendStatus(with: person.id) {
            case .friends:
                Label("Friends", systemImage: "checkmark")
                    .font(G.sans(12, weight: .medium)).foregroundStyle(G.sage)
            case .requested:
                Text("Requested")
                    .font(G.sans(12, weight: .medium)).foregroundStyle(G.lightRoast)
            case .theyRequested:
                pillButton("Accept", person: person)
                    .accessibilityHint("\(person.name) already sent you a request")
            case .none:
                pillButton("Add", person: person)
            }
        }
    }

    private func pillButton(_ title: String, person: GroundsUserProfile) -> some View {
        Button {
            sending.insert(person.id)
            let me = GroundsUserProfile(
                id: auth.currentUser.id, username: auth.currentUser.username,
                name: auth.currentUser.name, bio: auth.currentUser.bio
            )
            Task {
                await social.sendFriendRequest(from: me, to: person)
                sending.remove(person.id)
            }
        } label: {
            Text(title).font(G.sans(12, weight: .bold))
                .foregroundStyle(G.parchment)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(G.stampRed)
                .clipShape(Capsule())
        }
    }
}
