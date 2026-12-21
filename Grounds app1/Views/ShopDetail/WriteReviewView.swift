import SwiftUI
import PhotosUI

struct WriteReviewView: View {
    let shop: CoffeeShop
    /// Your earlier review of this shop, if any. Editing replaces it.
    var existing: Review? = nil
    /// The review, plus new photos (nil = keep existing, [] = remove them).
    let onSave: (Review, [UIImage]?) async -> Bool
    var onDelete: (() async -> Bool)? = nil

    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var auth: AuthService
    @EnvironmentObject var community: CommunityService
    @State private var rating: Double = 0
    @State private var titleText  = ""
    @State private var reviewText = ""
    @State private var drink  = ""
    @State private var submitted = false
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var confirmDelete = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var newPhotos: [UIImage] = []
    @State private var photosChanged = false
    @State private var showPro = false

    let drinks = ["Espresso","Latte","Cappuccino","Cortado","Cold Brew",
                  "Pour-Over","Flat White","Americano","Mocha","Matcha Latte"]

    private var trimmedBody: String { reviewText.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSubmit: Bool { rating > 0 && trimmedBody.count >= 10 && !isSaving }

    private func post() {
        guard ContentFilter.isClean(titleText + " " + reviewText) else {
            saveError = ContentFilter.reviewMessage
            return
        }
        isSaving = true
        saveError = nil
        let review = Review(
            id: existing?.id ?? UUID().uuidString,
            shopID: shop.id,
            userID: auth.currentUser.id,
            userName: auth.currentUser.name,
            userAvatar: nil,
            rating: rating,
            title: titleText.trimmingCharacters(in: .whitespacesAndNewlines),
            body: trimmedBody,
            photoURLs: [],
            videoURL: nil,
            date: Date(),
            likes: 0,
            isVerifiedVisit: true,
            isFromGrounds: true,
            drink: drink.isEmpty ? nil : drink
        )
        Task {
            let ok = await onSave(review, photosChanged ? newPhotos : nil)
            isSaving = false
            if ok {
                withAnimation { submitted = true }
            } else {
                saveError = community.errorMessage ?? "Couldn't post your review. Please try again."
            }
        }
    }

    var body: some View {
        form
            .onAppear {
                guard let existing, rating == 0 else { return }
                rating = existing.rating
                titleText = existing.title
                reviewText = existing.body
                drink = existing.drink ?? ""
            }
            .onChange(of: pickerItems) { _, items in
                Task {
                    var images: [UIImage] = []
                    for item in items.prefix(3) {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let image = UIImage(data: data) { images.append(image) }
                    }
                    newPhotos = images
                    photosChanged = true
                }
            }
            .sheet(isPresented: $showPro) { SubscriptionView() }
            .confirmationDialog("Delete your review of \(shop.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete review", role: .destructive) {
                    Task {
                        if await onDelete?() == true { dismiss() }
                        else { saveError = community.errorMessage ?? "Couldn't delete your review. Please try again." }
                    }
                }
            }
    }

    /// Photos are a Pro perk: Pro gets a picker, everyone else sees what Pro adds.
    @ViewBuilder
    private var photoSection: some View {
        let keptCount = photosChanged ? 0 : (existing?.photoURLs.count ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            Text("Photos").font(G.sans(13, weight: .semibold)).foregroundStyle(G.lightRoast)
            if auth.currentUser.isPremium {
                if !newPhotos.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(newPhotos.indices, id: \.self) { i in
                                Image(uiImage: newPhotos[i]).resizable().scaledToFill()
                                    .frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.small))
                            }
                        }
                    }
                } else if keptCount > 0 {
                    Text(keptCount == 1 ? "1 photo attached" : "\(keptCount) photos attached")
                        .font(G.sans(14)).foregroundStyle(G.darkRoast)
                }
                HStack(spacing: 16) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 3, matching: .images) {
                        Label(newPhotos.isEmpty && keptCount == 0 ? "Add up to 3 photos" : "Choose different photos",
                              systemImage: "photo.on.rectangle")
                            .font(G.sans(15, weight: .medium)).foregroundStyle(G.stampRed)
                    }
                    if !newPhotos.isEmpty || keptCount > 0 {
                        Button("Remove") {
                            pickerItems = []; newPhotos = []; photosChanged = true
                        }
                        .font(G.sans(15)).foregroundStyle(G.lightRoast)
                    }
                }
            } else {
                Button { showPro = true } label: {
                    HStack {
                        Label("Add photos to your review", systemImage: "photo.on.rectangle")
                        Spacer()
                        Image(systemName: "crown.fill").foregroundStyle(G.stampRed)
                    }
                    .font(G.sans(15)).foregroundStyle(G.darkRoast)
                    .padding(14)
                    .background(G.kraft)
                    .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                }
                .buttonStyle(.pressable)
            }
        }
    }

    private var form: some View {
        ZStack {
            G.parchment.ignoresSafeArea()
            if submitted {
                SubmittedView(isEdit: existing != nil) { dismiss() }
            } else {
                ScrollView {
                    VStack(spacing: 20) {

                        // Header
                        VStack(spacing: 6) {
                            Text(existing == nil ? "Review" : "Edit your review").font(G.serif(22, weight: .bold)).foregroundStyle(G.darkRoast)
                            Text(shop.name).font(G.sans(15)).foregroundStyle(G.lightRoast)
                        }
                        .padding(.top, 20)

                        // Star picker
                        VStack(spacing: 8) {
                            Text("Overall rating").font(G.sans(13, weight: .semibold)).foregroundStyle(G.lightRoast)
                            HStack(spacing: 10) {
                                ForEach(1...5, id: \.self) { i in
                                    Image(systemName: Double(i) <= rating ? "star.fill" : "star")
                                        .font(.system(size: 34))
                                        .foregroundStyle(Double(i) <= rating ? G.stampRed : G.kraftLine)
                                        .onTapGesture {
                                            withAnimation(.spring(response: 0.2)) { rating = Double(i) }
                                        }
                                        .scaleEffect(Double(i) <= rating ? 1.1 : 1.0)
                                        .animation(.spring(response: 0.2), value: rating)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .background(G.kraft)
                        .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))

                        // What did you have?
                        VStack(alignment: .leading, spacing: 8) {
                            Text("What did you have?").font(G.sans(13, weight: .semibold)).foregroundStyle(G.lightRoast)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(drinks, id: \.self) { d in
                                        Button { drink = drink == d ? "" : d } label: {
                                            Text(d).font(G.sans(12, weight: .medium))
                                                .foregroundStyle(drink == d ? G.parchment : G.darkRoast)
                                                .padding(.horizontal, 12).padding(.vertical, 7)
                                                .background(drink == d ? G.stampRed : G.kraft)
                                                .clipShape(Capsule())
                                                .overlay(Capsule().stroke(G.kraftLine, lineWidth: drink == d ? 0 : 1))
                                        }
                                    }
                                }
                            }
                        }

                        // Title
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Title (optional)").font(G.sans(13, weight: .semibold)).foregroundStyle(G.lightRoast)
                            TextField("Sum it up in one line…", text: $titleText)
                                .textFieldStyle(GroundsFieldStyle())
                        }

                        // Review body
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Your review").font(G.sans(13, weight: .semibold)).foregroundStyle(G.lightRoast)
                                Spacer()
                                Text("\(reviewText.count)/500").font(G.mono(11)).foregroundStyle(G.lightRoast)
                            }
                            ZStack(alignment: .topLeading) {
                                if reviewText.isEmpty {
                                    Text("What you loved, what to order, the vibe…")
                                        .font(G.sans(14)).foregroundStyle(G.lightRoast).padding(14)
                                }
                                TextEditor(text: $reviewText)
                                    .font(G.sans(14))
                                    .foregroundStyle(G.darkRoast)
                                    .scrollContentBackground(.hidden)
                                    .background(Color.clear)
                                    .frame(minHeight: 120)
                                    .padding(10)
                                    .onChange(of: reviewText) {
                                        if reviewText.count > 500 {
                                            reviewText = String(reviewText.prefix(500))
                                        }
                                    }
                            }
                            .background(G.kraft)
                            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        }

                        photoSection

                        if let saveError {
                            Text(saveError)
                                .font(G.sans(13))
                                .foregroundStyle(G.stampRed)
                                .multilineTextAlignment(.center)
                        }

                        Button(action: post) {
                            ZStack {
                                Label(existing == nil ? "Post review" : "Update review", systemImage: "paperplane.fill")
                                    .opacity(isSaving ? 0 : 1)
                                if isSaving { ProgressView().tint(G.parchment) }
                            }
                            .font(G.sans(16, weight: .semibold))
                            .foregroundStyle(G.parchment)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(G.stampRed)
                            .clipShape(RoundedRectangle(cornerRadius: G.Radius.card))
                        }
                        .buttonStyle(.pressable)
                        .sensoryFeedback(.success, trigger: submitted) { _, done in done }
                        .sensoryFeedback(.warning, trigger: saveError) { _, e in e != nil }
                        .disabled(!canSubmit)
                        .opacity(canSubmit || isSaving ? 1 : 0.4)

                        Text("Your review shows on this shop's page in Grounds, with your name.")
                            .font(G.sans(12))
                            .foregroundStyle(G.lightRoast)
                            .multilineTextAlignment(.center)

                        if existing != nil, onDelete != nil {
                            Button("Delete review", role: .destructive) { confirmDelete = true }
                                .font(G.sans(15))
                                .foregroundStyle(G.stampRed)
                                .padding(.top, 4)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }
}

struct SubmittedView: View {
    var isEdit = false
    let onDone: () -> Void
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            StampMark(symbol: "checkmark", isSymbolName: true, size: 90, rotation: -6)
            Text(isEdit ? "Review updated" : "Review posted").font(G.serif(24, weight: .bold)).foregroundStyle(G.darkRoast)
            Text("Thanks for helping people find good coffee.")
                .font(G.sans(15)).foregroundStyle(G.lightRoast).multilineTextAlignment(.center)
            Spacer()
            GButton("Done", action: onDone).padding(.horizontal, 40)
        }
        .padding(24)
    }
}
