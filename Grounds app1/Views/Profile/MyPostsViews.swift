import SwiftUI

// Profile: everything you've posted (check-in photos, review photos, reviews),
// tappable so you can look back through it.

struct PhotoViewerItem: Identifiable {
    let photos: [MyPhoto]
    let start: Int
    var id: String { photos.indices.contains(start) ? photos[start].id : "none" }
}

/// "Your photos" and "Your reviews" on the Profile.
struct YourPostsSection: View {
    let posts: MyPosts?
    let isLoading: Bool
    let failed: Bool
    /// nil for your own Profile; a friend's first name on theirs.
    var ownerName: String? = nil
    var onRetry: () -> Void

    private var photosTitle: String { ownerName == nil ? "Your photos" : "Photos" }
    private var reviewsTitle: String { ownerName == nil ? "Your reviews" : "Reviews" }

    @State private var viewer: PhotoViewerItem?
    @State private var openReview: Review?
    @State private var showAllPhotos = false
    @State private var showAllReviews = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let posts {
                if !posts.photos.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader(photosTitle, count: posts.photos.count,
                                      showAll: posts.photos.count > 6) { showAllPhotos = true }
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(Array(posts.photos.prefix(6).enumerated()), id: \.element.id) { i, photo in
                                Button { viewer = PhotoViewerItem(photos: posts.photos, start: i) } label: {
                                    PhotoTile(photo: photo)
                                }
                                .buttonStyle(.pressable)
                            }
                        }
                    }
                }
                if !posts.reviews.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeader(reviewsTitle, count: posts.reviews.count,
                                      showAll: posts.reviews.count > 3) { showAllReviews = true }
                        VStack(spacing: 8) {
                            ForEach(posts.reviews.prefix(3)) { review in
                                Button { openReview = review } label: {
                                    MyReviewRow(review: review, shopName: posts.shopNames[review.shopID])
                                }
                                .buttonStyle(.pressable)
                            }
                        }
                    }
                }
            } else if isLoading {
                VStack(alignment: .leading, spacing: 10) {
                    PaperSectionHeader(photosTitle)
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: G.Radius.small).fill(G.kraft).aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            } else if failed {
                Button(action: onRetry) {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text(ownerName == nil ? "Couldn't load your photos and reviews. Tap to try again." : "Couldn't load their photos and reviews. Tap to try again.")
                            .multilineTextAlignment(.leading)
                    }
                    .font(G.sans(13))
                    .foregroundStyle(G.lightRoast)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(G.kraft)
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                }
            }
        }
        .fullScreenCover(item: $viewer) { MyPhotoViewer(photos: $0.photos, startIndex: $0.start, ownerName: ownerName) }
        .sheet(item: $openReview) { review in
            MyReviewDetail(review: review, shopName: posts?.shopNames[review.shopID], ownerName: ownerName)
        }
        .sheet(isPresented: $showAllPhotos) { MyPhotosView(photos: posts?.photos ?? [], ownerName: ownerName) }
        .sheet(isPresented: $showAllReviews) {
            MyReviewsView(reviews: posts?.reviews ?? [], shopNames: posts?.shopNames ?? [:], ownerName: ownerName)
        }
    }

    private func sectionHeader(_ title: String, count: Int, showAll: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline) {
            PaperSectionHeader(title, subtitle: "\(count)")
            if showAll {
                Button("See all", action: action)
                    .font(G.sans(13, weight: .semibold))
                    .foregroundStyle(G.stampRed)
            }
        }
    }
}

struct PhotoTile: View {
    let photo: MyPhoto
    var body: some View {
        Color(G.kraft)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                CachedAsyncImage(url: photo.url) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFill() }
                    else { Color(G.kraftLine) }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
            .contentShape(Rectangle())
            .accessibilityLabel("Photo at \(photo.shopName), \(photo.date.formatted(date: .abbreviated, time: .omitted))")
    }
}

struct MyReviewRow: View {
    let review: Review
    let shopName: String?
    var body: some View {
        HStack(spacing: 12) {
            if let first = review.photoURLs.first, let url = URL(string: first) {
                CachedAsyncImage(url: url) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFill() } else { Color(G.kraftLine) }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(shopName ?? "A coffee shop")
                    .font(G.sans(14, weight: .semibold))
                    .foregroundStyle(G.darkRoast)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    StarRow(rating: review.rating, size: 11)
                    Text(review.date.formatted(.dateTime.month(.abbreviated).day().year()))
                        .font(G.mono(10))
                        .foregroundStyle(G.lightRoast)
                }
                Text(review.title.isEmpty ? review.body : review.title)
                    .font(G.sans(12))
                    .foregroundStyle(G.lightRoast)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(G.lightRoast)
        }
        .padding(12)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
    }
}

/// Every photo you've posted, newest first.
struct MyPhotosView: View {
    let photos: [MyPhoto]
    var ownerName: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var viewer: PhotoViewerItem?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                        Button { viewer = PhotoViewerItem(photos: photos, start: i) } label: { PhotoTile(photo: photo) }
                            .buttonStyle(.pressable)
                    }
                }
                .padding(12)
            }
            .background(G.parchment)
            .navigationTitle(ownerName.map { "\($0)'s photos" } ?? "Your photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .fullScreenCover(item: $viewer) { MyPhotoViewer(photos: $0.photos, startIndex: $0.start, ownerName: ownerName) }
    }
}

/// Every review you've written, newest first.
struct MyReviewsView: View {
    let reviews: [Review]
    let shopNames: [String: String]
    var ownerName: String? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(reviews) { review in
                        NavigationLink {
                            MyReviewDetailContent(review: review, shopName: shopNames[review.shopID], ownerName: ownerName)
                        } label: {
                            MyReviewRow(review: review, shopName: shopNames[review.shopID])
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(16)
            }
            .background(G.parchment)
            .navigationTitle(ownerName.map { "\($0)'s reviews" } ?? "Your reviews")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct MyReviewDetail: View {
    let review: Review
    let shopName: String?
    var ownerName: String? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            MyReviewDetailContent(review: review, shopName: shopName, ownerName: ownerName)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct MyReviewDetailContent: View {
    let review: Review
    let shopName: String?
    var ownerName: String? = nil
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(shopName ?? "A coffee shop")
                    .font(G.serif(24, weight: .bold))
                    .foregroundStyle(G.darkRoast)
                Text("Posted \(review.date.formatted(date: .long, time: .omitted)) · visible to everyone on Grounds")
                    .font(G.sans(12))
                    .foregroundStyle(G.lightRoast)
                // Same card other people see on the shop page; tap a photo to enlarge it.
                ReviewCard(review: review, isMine: ownerName == nil)
            }
            .padding(16)
        }
        .background(G.parchment)
        .navigationTitle(ownerName.map { "\($0)'s review" } ?? "Your review")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Swipe through your photos with where and when each was posted.
struct MyPhotoViewer: View {
    let photos: [MyPhoto]
    var ownerName: String? = nil
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss

    init(photos: [MyPhoto], startIndex: Int, ownerName: String? = nil) {
        self.photos = photos
        self.ownerName = ownerName
        _index = State(initialValue: min(max(0, startIndex), max(0, photos.count - 1)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(photos.indices, id: \.self) { i in
                    CachedAsyncImage(url: photos[i].url) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFit()
                        case .failure: Image(systemName: "photo").font(.largeTitle).foregroundStyle(.white.opacity(0.5))
                        default: ProgressView().tint(.white)
                        }
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack {
                HStack {
                    Text("\(index + 1) of \(photos.count)")
                        .font(G.mono(12)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.18), in: Circle())
                    }
                    .accessibilityLabel("Close")
                }
                .padding(.horizontal, 20)
                Spacer()
                if photos.indices.contains(index) {
                    let photo = photos[index]
                    VStack(alignment: .leading, spacing: 4) {
                        Text(photo.shopName).font(G.sans(16, weight: .semibold))
                        Text("\(photo.fromReview ? (ownerName.map { "In \($0)'s review" } ?? "In your review") : "Check-in") · \(photo.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(G.sans(13)).opacity(0.8)
                        if let caption = photo.caption, !caption.isEmpty {
                            Text(caption).font(G.sans(14))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }
}
