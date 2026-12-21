import Foundation

/// Espresso machines coffee people care about, for the shop page's Coffee Bar card.
enum EspressoMachine: String, CaseIterable, Identifiable {
    case laMarzocco      = "La Marzocco"
    case slayer          = "Slayer"
    case synesso         = "Synesso"
    case victoriaArduino = "Victoria Arduino"
    case keesVanDerWesten = "Kees van der Westen"
    case modbar          = "Modbar"
    case sanremo         = "Sanremo"
    case nuovaSimonelli  = "Nuova Simonelli"
    case faema           = "Faema"
    case rancilio        = "Rancilio"
    case lelit           = "Lelit"
    case other           = "Other"

    var id: String { rawValue }

    /// Phrases that identify this machine in review text.
    var reviewKeywords: [String] {
        switch self {
        case .laMarzocco:       return ["la marzocco", "marzocco", "linea pb", "strada"]
        case .slayer:           return ["slayer"]
        case .synesso:          return ["synesso"]
        case .victoriaArduino:  return ["victoria arduino", "black eagle"]
        case .keesVanDerWesten: return ["kees van der westen", "kvdw", "spirit machine", "mirage machine"]
        case .modbar:           return ["modbar"]
        case .sanremo:          return ["sanremo"]
        case .nuovaSimonelli:   return ["nuova simonelli", "aurelia"]
        case .faema:            return ["faema", "e61"]
        case .rancilio:         return ["rancilio"]
        case .lelit:            return ["lelit"]
        case .other:            return []
        }
    }
}

/// One visitor's report of a shop's setup. nil = "didn't say".
struct CoffeeBarReport {
    let shopID: String
    let userID: String
    var machine: String?
    var houseSyrups: Bool?
    var roastsInHouse: Bool?
    var pourOver: Bool?
}

/// What the Coffee Bar card shows: visitor consensus plus anything spotted in reviews.
struct CoffeeBarSummary {
    struct Fact {
        let value: Bool
        let confirmations: Int
    }

    var machine: String?
    var machineConfirmations = 0
    var houseSyrups: Fact?
    var roastsInHouse: Fact?
    var pourOver: Fact?
    var visitorCount = 0

    /// Found in review text, used only where visitors haven't said.
    var machineFromReviews: String?
    var houseSyrupsFromReviews = false
    var roastsInHouseFromReviews = false
    var pourOverFromReviews = false

    var isEmpty: Bool {
        machine == nil && machineFromReviews == nil
            && houseSyrups == nil && roastsInHouse == nil && pourOver == nil
            && !houseSyrupsFromReviews && !roastsInHouseFromReviews && !pourOverFromReviews
    }

    init(reports: [CoffeeBarReport], reviewTexts: [String]) {
        visitorCount = reports.count

        let machines = reports.compactMap(\.machine)
        if let top = Dictionary(grouping: machines, by: { $0 }).max(by: { $0.value.count < $1.value.count }) {
            machine = top.key
            machineConfirmations = top.value.count
        }
        houseSyrups   = Self.majority(reports.compactMap(\.houseSyrups))
        roastsInHouse = Self.majority(reports.compactMap(\.roastsInHouse))
        pourOver      = Self.majority(reports.compactMap(\.pourOver))

        let text = reviewTexts.joined(separator: " ").lowercased()
        machineFromReviews = EspressoMachine.allCases.first { m in
            m.reviewKeywords.contains { text.contains($0) }
        }?.rawValue
        houseSyrupsFromReviews = [
            "house-made syrup", "housemade syrup", "house made syrup", "homemade syrup",
            "home-made syrup", "house syrup", "syrups are made in house", "syrups made in house",
            "syrups are made in-house", "in-house syrup", "makes their own syrup",
            "make their own syrup", "made their own syrup",
        ].contains { text.contains($0) }
        roastsInHouseFromReviews = [
            "roast their own", "roasts their own", "roasted in house", "roasted in-house",
            "in-house roast", "roast in house", "roast in-house", "on-site roast",
            "roasted on site", "roasted on-site",
        ].contains { text.contains($0) }
        pourOverFromReviews = ["pour over", "pour-over", "pourover", "v60", "chemex", "kalita"]
            .contains { text.contains($0) }
    }

    private static func majority(_ answers: [Bool]) -> Fact? {
        guard !answers.isEmpty else { return nil }
        let yes = answers.filter { $0 }.count
        let no = answers.count - yes
        return yes >= no ? Fact(value: true, confirmations: yes) : Fact(value: false, confirmations: no)
    }
}
