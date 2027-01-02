#if DEBUG
import Foundation

/// One photo in the trial: what the phone thought, what the person said, and what a
/// recogniser guessed. These stay in separate fields for good, so a guess can
/// never pass for a person's answer.
///
/// It holds the Photos identifier, never the picture or where it was taken.
/// Later additions must be optional, so files saved by an older build still open.
struct TrialPhoto: Codable, Identifiable, Equatable, Sendable {
    /// The photo's identifier in Apple Photos on this device.
    let id: String
    var takenAt: Date?

    // The phone's first pass. Never changed by a person.
    var firstPass: FirstPass
    var people: PeopleCheck

    // The person's review.
    /// Set when the photo was moved to the other group: a correction.
    var movedTo: Group?
    /// True once the person has looked at it, moved or not.
    var reviewed = false
    var inTestSet = false

    // The person's right answer.
    /// Half-finished labelling, kept so it survives a relaunch.
    var draft: TrialAnswer?
    /// Saved with "Save answer". Only now may a recogniser's guess be shown.
    var answer: TrialAnswer?

    // The recogniser's guess.
    var guess: TrialGuess?
    /// The right answer was edited after the guess was on screen, so the guess
    /// may have influenced it. Such photos are left out of the scores.
    var answerChangedAfterGuess: Bool?
    /// What the person accepted or changed of the guess. Kept apart from both the
    /// guess and the right answer.
    var confirmed: [TrialField: TrialConfirmed]?

    /// The group it is shown in now.
    var group: Group { movedTo ?? firstPass.group }

    enum Group: String, Codable, Sendable { case likely, unlikely, unchecked }
    enum PeopleCheck: String, Codable, Sendable { case none, found, unchecked }

    struct FirstPass: Codable, Equatable, Sendable {
        var group: Group
        /// How sure Vision is of its best architecture label, 0 to 1.
        var confidence: Double
        /// That label, e.g. "skyscraper". nil when it found none.
        var label: String?
    }
}

/// The right answer, as the person gave it.
struct TrialAnswer: Codable, Equatable, Sendable {
    enum Architecture: String, Codable, Sendable { case yes, no, unsure }

    var architecture: Architecture?
    var values: TrialValues = [:]
    /// Fields answered with "I don't know". Different from a field left empty,
    /// but neither is scored.
    var unknown: Set<TrialField> = []

    mutating func set(_ field: TrialField, to value: [String]) {
        values.set(field, to: value)
        if !value.isEmpty { unknown.remove(field) }
    }

    mutating func setUnknown(_ field: TrialField, _ on: Bool) {
        if on { values.set(field, to: []); unknown.insert(field) } else { unknown.remove(field) }
    }
}

/// A recogniser's guess for one photo.
struct TrialGuess: Codable, Equatable, Sendable {
    var recogniser: String
    /// Sample answers are made up. They are never scored or exported.
    var isSample: Bool
    var facts: [TrialField: TrialFact]
    /// What in the picture led to the guess.
    var evidence: String
    /// Answers that aren't in Archipic's vocabulary or don't suit the type. They
    /// were taken out of `facts` and count as mistakes.
    var dropped: [TrialDropped]?

    var values: TrialValues { facts.mapValues(\.value) }
}

struct TrialDropped: Codable, Equatable, Hashable, Sendable {
    var field: TrialField
    var value: String
}

/// The person's decision about one suggested field.
struct TrialConfirmed: Codable, Equatable, Sendable {
    enum How: String, Codable, Sendable { case accepted, edited, cleared }
    var value: [String]
    var how: How
}

struct TrialFact: Codable, Equatable, Sendable {
    enum Confidence: String, Codable, Sendable { case sure, possibly, unknown }
    var value: [String]
    var confidence: Confidence
    /// Where the fact comes from. Empty means unconfirmed.
    var sources: [String] = []
}
#endif
