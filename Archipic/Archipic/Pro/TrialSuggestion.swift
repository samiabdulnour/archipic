#if DEBUG
import Foundation

/// The rules for a recogniser's answer: what is allowed in, and what happens when
/// the person accepts, edits or clears a part of it.
enum TrialSuggestion {
    // MARK: Checking

    /// Holds a raw answer against the vocabulary. Anything that isn't in it, or
    /// doesn't suit the type, is moved to `dropped`. Nothing is ever added to the
    /// vocabulary. Words that only differ in capitals are put right.
    static func checked(_ raw: TrialGuess) -> TrialGuess {
        var out = raw
        out.facts = [:]
        var dropped: [TrialDropped] = []
        var clean: TrialValues = [:]

        // In order, because later fields depend on earlier ones: first the type, then
        // the typology, then the room.
        let type = allowed(.type, raw.facts[.type]?.value ?? [], given: [:]).first
        let suits = TrialField.tagOptions(for: type) + TrialField.facts
        for field in suits + TrialField.allCases.filter({ !suits.contains($0) }) {
            guard var fact = raw.facts[field] else { continue }
            let given = fact.value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            var kept = suits.contains(field) ? allowed(field, given, given: clean) : []
            if !field.isMultiple { kept = Array(kept.prefix(1)) }
            // What went in and didn't come out was dropped.
            var left = kept
            for value in given {
                if let i = left.firstIndex(where: { matches(value, $0, field, clean) }) { left.remove(at: i) }
                else { dropped.append(TrialDropped(field: field, value: value)) }
            }
            guard !kept.isEmpty else { continue }
            fact.value = kept
            fact.sources = fact.sources.filter { !$0.isEmpty }
            out.facts[field] = fact
            clean[field] = kept
        }
        out.dropped = dropped
        return out
    }

    /// The values that may stay, spelled the way Archipic stores them.
    private static func allowed(_ field: TrialField, _ values: [String], given clean: TrialValues) -> [String] {
        guard field.isFixed else { return values }
        let options = TrialVocabulary.options(for: field, given: clean)
        var out: [String] = []
        for value in values {
            if let id = options.first(where: { same(value, $0.id) || same(value, $0.label) })?.id, !out.contains(id) { out.append(id) }
        }
        return out
    }

    private static func matches(_ value: String, _ id: String, _ field: TrialField, _ clean: TrialValues) -> Bool {
        same(value, id) || same(value, TrialVocabulary.label(id, for: field, given: clean))
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    // MARK: Accepting

    /// The guess with the person's decisions on top: what the screen shows.
    static func shown(_ photo: TrialPhoto) -> TrialValues {
        var out = photo.guess?.values ?? [:]
        for (field, decision) in photo.confirmed ?? [:] { out[field] = decision.value.isEmpty ? nil : decision.value }
        return out
    }

    /// A suggestion can stop making sense once the person changes something else:
    /// "Bedroom" after the typology became Office. Then it can't be accepted.
    static func canAccept(_ field: TrialField, in photo: TrialPhoto) -> Bool {
        guard let fact = photo.guess?.facts[field], !fact.value.isEmpty, fact.confidence != .unknown else { return false }
        let now = shown(photo)
        guard (TrialField.tagOptions(for: now.first(.type)) + TrialField.facts).contains(field) else { return false }
        guard field.isFixed else { return true }
        let options = Set(TrialVocabulary.options(for: field, given: now).map(\.id))
        return fact.value.allSatisfy(options.contains)
    }

    static func confirming(_ field: TrialField, _ value: [String], _ how: TrialConfirmed.How,
                           in photo: TrialPhoto) -> [TrialField: TrialConfirmed] {
        var out = photo.confirmed ?? [:]
        // `set` also clears what depended on the old value; drop those decisions too.
        var values = out.mapValues(\.value)
        values.set(field, to: value)
        out = out.filter { $0.value.value.isEmpty || values[$0.key] != nil }
        out[field] = TrialConfirmed(value: value, how: how)
        return out
    }

    /// Accepts every suggestion that hasn't been decided yet.
    static func acceptingAll(in photo: TrialPhoto) -> [TrialField: TrialConfirmed] {
        var photo = photo
        for field in TrialField.allCases where photo.confirmed?[field] == nil && canAccept(field, in: photo) {
            photo.confirmed = confirming(field, photo.guess?.facts[field]?.value ?? [], .accepted, in: photo)
        }
        return photo.confirmed ?? [:]
    }
}
#endif
