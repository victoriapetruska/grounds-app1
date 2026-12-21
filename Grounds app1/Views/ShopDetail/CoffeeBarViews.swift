import SwiftUI

/// "The Coffee Bar" card on the shop page: espresso machine, house-made syrups,
/// in-house roasting and pour-over. Visitor reports first, review mentions as backup.
struct CoffeeBarCard: View {
    let summary: CoffeeBarSummary
    let canEdit: Bool
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("THE COFFEE BAR")
                    .font(G.mono(11))
                    .foregroundStyle(G.lightRoast)
                Spacer()
                if canEdit {
                    Button(action: onEdit) {
                        Label(summary.visitorCount > 0 ? "Update" : "Add details",
                              systemImage: "square.and.pencil")
                            .font(G.sans(12, weight: .semibold))
                            .foregroundStyle(G.stampRed)
                    }
                }
            }

            if summary.isEmpty {
                Text("You've been here. Know their espresso machine or whether they make their own syrups? Add it for other coffee lovers.")
                    .font(G.sans(13))
                    .foregroundStyle(G.lightRoast)
            } else {
                VStack(spacing: 10) {
                    if let machine = summary.machine {
                        row(icon: "cup.and.saucer.fill", title: "Espresso machine", value: machine,
                            source: confirmed(summary.machineConfirmations))
                    } else if let machine = summary.machineFromReviews {
                        row(icon: "cup.and.saucer.fill", title: "Espresso machine", value: machine,
                            source: "Mentioned in reviews")
                    }
                    fact(icon: "drop.fill", title: "House-made syrups",
                         fact: summary.houseSyrups, fromReviews: summary.houseSyrupsFromReviews)
                    fact(icon: "flame.fill", title: "Roasts their own beans",
                         fact: summary.roastsInHouse, fromReviews: summary.roastsInHouseFromReviews)
                    fact(icon: "drop.triangle.fill", title: "Pour-over",
                         fact: summary.pourOver, fromReviews: summary.pourOverFromReviews)
                }
            }
        }
        .padding(14)
        .background(G.kraft)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(G.kraftLine, lineWidth: 1))
    }

    private func confirmed(_ n: Int) -> String {
        n == 1 ? "1 visitor" : "\(n) visitors"
    }

    @ViewBuilder
    private func fact(icon: String, title: String, fact: CoffeeBarSummary.Fact?, fromReviews: Bool) -> some View {
        if let fact {
            row(icon: icon, title: title, value: fact.value ? "Yes" : "No",
                source: confirmed(fact.confirmations))
        } else if fromReviews {
            row(icon: icon, title: title, value: "Yes", source: "Mentioned in reviews")
        }
    }

    private func row(icon: String, title: String, value: String, source: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(G.stampRed)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(G.sans(13)).foregroundStyle(G.darkRoast.opacity(0.8))
                Text(source).font(G.mono(10)).foregroundStyle(G.lightRoast)
            }
            Spacer()
            Text(value)
                .font(G.sans(14, weight: .semibold))
                .foregroundStyle(G.darkRoast)
        }
    }
}

/// Form for a visitor to report a shop's setup. Every answer is optional.
struct EditCoffeeBarView: View {
    let shopName: String
    @State var report: CoffeeBarReport
    let onSave: (CoffeeBarReport) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Espresso machine", selection: Binding(
                        get: { report.machine ?? "" },
                        set: { report.machine = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("Not sure").tag("")
                        ForEach(EspressoMachine.allCases) { m in
                            Text(m.rawValue).tag(m.rawValue)
                        }
                    }
                } footer: {
                    Text("Usually on the front of the machine behind the counter.")
                }

                Section {
                    tri("House-made syrups", $report.houseSyrups)
                    tri("Roasts their own beans", $report.roastsInHouse)
                    tri("Pour-over", $report.pourOver)
                }
            }
            .scrollContentBackground(.hidden)
            .background(G.parchment)
            .navigationTitle(shopName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") {
                            isSaving = true
                            Task {
                                let ok = await onSave(report)
                                isSaving = false
                                if ok { dismiss() }
                            }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
        .tint(G.stampRed)
    }

    private func tri(_ title: String, _ value: Binding<Bool?>) -> some View {
        Picker(title, selection: Binding(
            get: { value.wrappedValue.map { $0 ? 1 : 0 } ?? -1 },
            set: { value.wrappedValue = $0 == -1 ? nil : ($0 == 1) }
        )) {
            Text("Not sure").tag(-1)
            Text("Yes").tag(1)
            Text("No").tag(0)
        }
    }
}
