import Foundation

/// Decides what counts as a Grounds shop: an actual coffee shop (not a restaurant,
/// bar, gas station or grocery store that happens to sell coffee), and independent
/// or a small local chain rather than a big national/international one.
nonisolated enum ShopFilter {

    /// Big chains. Small local chains are deliberately NOT listed: they're welcome.
    static let chainDenylist: [String] = [
        // Coffee chains
        "starbucks", "dunkin", "peet's coffee", "peets coffee", "tim hortons",
        "costa coffee", "dutch bros", "caribou coffee", "coffee bean & tea leaf",
        "the coffee bean", "tully's coffee", "biggby", "scooter's coffee",
        "scooters coffee", "gloria jean's", "gloria jeans", "black rifle coffee",
        "philz coffee", "pret a manger", "joe & the juice", "joe and the juice",
        "blue bottle coffee", "la colombe", "nespresso", "second cup",
        "human bean", "ziggi's coffee", "7 brew", "seven brew", "aroma joe's",
        // Bakery / restaurant chains that serve coffee
        "krispy kreme", "panera", "le pain quotidien", "paris baguette",
        "tous les jours", "au bon pain", "corner bakery", "einstein bros",
        "bruegger's", "tropical smoothie cafe", "chicken salad chick",
        "cinnabon", "auntie anne's", "insomnia cookies", "crumbl",
        // Fast food
        "mccafe", "mcdonald's", "mcdonalds", "burger king", "wendy's",
        "taco bell", "chick-fil-a", "subway", "ihop", "denny's", "waffle house",
        "cracker barrel", "panda express",
        // Gas stations / convenience / big box
        "7-eleven", "7 eleven", "circle k", "wawa", "quiktrip", "speedway",
        "sheetz", "casey's general store", "caseys general store",
        "cumberland farms", "racetrac", "kwik trip", "ampm", "am/pm",
        "target", "walmart", "costco", "barnes & noble", "whole foods",
    ]

    /// Google place types that mean "this is not a coffee shop".
    static let excludedTypes: Set<String> = [
        "restaurant", "meal_delivery", "meal_takeaway", "bar", "night_club",
        "lodging", "gas_station", "convenience_store", "supermarket",
        "grocery_or_supermarket", "department_store", "shopping_mall",
        "liquor_store", "casino", "movie_theater",
    ]

    /// Words in a name that clearly mean coffee. These rescue a place Google also tags
    /// as a restaurant (e.g. "Joe's Coffee & Kitchen"). "Cafe" alone is NOT one of them,
    /// since plenty of restaurants are called "Cafe Something".
    static let strongCoffeeWords = [
        "coffee", "espresso", "roaster", "roastery", "roasting", "roasters",
        "kaffe", "kaffee", "caffè", "caffe", "brew bar", "coffeehouse",
    ]

    /// Words in a name that suggest a restaurant or bar.
    static let restaurantWords = [
        "pizza", "pizzeria", "grill", "burger", "sushi", "taco", "taqueria",
        "bbq", "barbecue", "steak", "diner", "tavern", "pub", "brewery",
        "brewing co", "wings", "ramen", "pho", "noodle", "trattoria",
        "osteria", "cantina", "kitchen & bar", "bar & grill", "deli",
        "bagel", "donut", "doughnut", "hotel", "inn",
    ]

    static func isChain(_ name: String) -> Bool {
        let n = name.lowercased()
        return chainDenylist.contains { n.contains($0) }
    }

    static func hasStrongCoffeeName(_ name: String) -> Bool {
        let n = name.lowercased()
        return strongCoffeeWords.contains { n.contains($0) }
    }

    /// Full check for a Google Places result.
    static func isCoffeeShop(name: String, types: [String]) -> Bool {
        guard !isChain(name) else { return false }
        let coffeeName = hasStrongCoffeeName(name)
        let n = name.lowercased()
        if !coffeeName {
            if types.contains(where: excludedTypes.contains) { return false }
            if restaurantWords.contains(where: { n.contains($0) }) { return false }
            // A bakery that doesn't call itself a coffee place is a bakery.
            if types.contains("bakery") { return false }
        }
        return true
    }

    /// Apple Maps results have no type list, only the cafe category and a name.
    static func isCoffeeShop(name: String) -> Bool {
        isCoffeeShop(name: name, types: [])
    }
}
