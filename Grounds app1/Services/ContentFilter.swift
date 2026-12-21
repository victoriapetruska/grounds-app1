import Foundation

/// Blocks slurs and strong profanity in text other people will see (reviews, bios,
/// names), as App Review Guideline 1.2 requires for user-generated content. Mild words
/// ("damn", "crap") are allowed: people describe bad coffee honestly.
///
/// Works on a normalized copy of the text: lowercase, accents removed, common symbol
/// swaps undone (sh1t → shit), spaced-out letters joined (f u c k), and letters
/// stretched 3+ times squeezed back (fuuuuck → fuck).
nonisolated enum ContentFilter {

    static let reviewMessage = "Please keep it friendly. Reviews on Grounds can't include slurs or strong profanity."
    static let bioMessage    = "Please keep your bio friendly. It can't include slurs or strong profanity."

    /// True when the text has nothing on the block lists.
    static func isClean(_ text: String) -> Bool {
        let normalized = normalize(text)
        let tokens = normalized.split { !$0.isLetter }.map(String.init)
        if tokens.contains(where: { wholeWords.contains($0) }) { return false }
        // Joined-up text ("coffeeisfuckinggreat", usernames) is checked for the few
        // words that never appear inside an innocent word.
        let squashed = tokens.joined()
        return !anywhere.contains { squashed.contains($0) }
    }

    static func normalize(_ text: String) -> String {
        var s = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let swaps: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s",
                                             "7": "t", "@": "a", "$": "s", "!": "i", "|": "l"]
        s = String(s.map { swaps[$0] ?? $0 })
        // Squeeze runs of 3+ of the same letter down to one.
        var out = ""
        var run: (ch: Character, count: Int)? = nil
        for ch in s {
            if let r = run, r.ch == ch {
                run = (ch, r.count + 1)
                if r.count + 1 <= 2 { out.append(ch) }
                if r.count + 1 == 3 { out.removeLast() }
            } else {
                run = (ch, 1)
                out.append(ch)
            }
        }
        return out
    }

    /// Matched only as whole words, so "spicy", "Scunthorpe"-style and "raccoon"
    /// words aren't caught.
    private static let wholeWords: Set<String> = [
        // strong profanity
        "fuck", "fucks", "fucked", "fucker", "fuckers", "fucking", "fuckin", "fck", "fcking",
        "motherfucker", "motherfuckers", "shit", "shits", "shitty", "bullshit", "shithole",
        "bitch", "bitches", "bitchy", "cunt", "cunts", "dick", "dicks", "dickhead",
        "cock", "cocks", "cocksucker", "pussy", "pussies", "asshole", "assholes",
        "bastard", "bastards", "whore", "whores", "slut", "sluts", "twat", "twats",
        "wanker", "wankers", "prick", "pricks", "douche", "douchebag", "jackass", "dumbass",
        // slurs
        "nigger", "niggers", "nigga", "niggas", "faggot", "faggots", "fag", "fags",
        "retard", "retards", "retarded", "tranny", "trannies", "dyke", "dykes",
        "chink", "chinks", "spic", "spics", "kike", "kikes", "wetback", "wetbacks",
        "gook", "gooks", "beaner", "beaners", "coon", "coons", "raghead", "ragheads",
        "towelhead", "towelheads", "paki", "pakis", "gypo", "gyppo", "spastic", "tard",
    ]

    /// Also matched inside longer strings.
    private static let anywhere: [String] = [
        "fuck", "nigger", "nigga", "faggot", "motherfuck", "cocksuck",
    ]
}
