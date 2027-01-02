#if DEBUG
import Foundation

/// Compares one guessed field with the right answer.
enum TrialCompare {
    enum Verdict: String, Sendable { case right, partly, wrong, noAnswer }

    static func verdict(_ field: TrialField, right: [String], guess: TrialFact?) -> Verdict {
        guard let guess, guess.confidence != .unknown,
              guess.value.contains(where: { !$0.isEmpty }) else { return .noAnswer }
        if field.isFixed { return overlap(Set(right), Set(guess.value)) }
        if field == .year || field == .yearBuilt {
            let a = years(right), b = years(guess.value)
            if !a.isEmpty || !b.isEmpty { return overlap(a, b) }
        }
        return names(right.joined(separator: " "), guess.value.joined(separator: " "))
    }

    /// All the same is right, some in common is partly, nothing is wrong.
    private static func overlap(_ a: Set<String>, _ b: Set<String>) -> Verdict {
        if a == b { return .right }
        return a.isDisjoint(with: b) ? .wrong : .partly
    }

    private static func years(_ texts: [String]) -> Set<String> {
        Set(texts.flatMap { $0.matches(of: #/\b\d{4}\b/#).map { String($0.output) } })
    }

    /// Words that many buildings share. Having only these in common means nothing:
    /// "Tate Modern" and "Museum of Modern Art" are not half the same.
    private static let common: Set<String> = [
        "the", "of", "and", "in", "at", "de", "la", "le", "du", "der", "die", "das", "von", "van",
        "house", "building", "museum", "tower", "villa", "church", "centre", "center", "hall",
        "office", "library", "station", "bridge", "architects", "architect", "architecture", "studio",
    ]

    /// Same words, whatever the order, capitals or accents: right. One name
    /// wholly inside the other ("Savoye" and "Villa Savoye"): partly.
    private static func names(_ a: String, _ b: String) -> Verdict {
        let x = words(a), y = words(b)
        if x == y { return .right }
        let shorter = x.count <= y.count ? x : y, longer = x.count <= y.count ? y : x
        let telling = shorter.subtracting(common)
        return !telling.isEmpty && shorter.subtracting(common).isSubset(of: longer) ? .partly : .wrong
    }

    private static func words(_ text: String) -> Set<String> {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                 locale: Locale(identifier: "en"))
        return Set(plain.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            .subtracting(["the", "of", "and"])
    }
}
#endif
