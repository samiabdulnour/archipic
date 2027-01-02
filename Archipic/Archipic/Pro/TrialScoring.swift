#if DEBUG
import Foundation

/// How well the phone's own first pass did, judged by the person's corrections.
struct FirstPassScore: Equatable, Sendable {
    var found = 0            // architecture, and put in "Likely"
    var missed = 0           // architecture, but put in "Probably not"
    var wronglyIncluded = 0  // not architecture, but put in "Likely"
    var rightlyLeftOut = 0
    var couldNotCheck = 0    // Vision failed, so neither right nor wrong
    var notReviewed = 0      // nobody has said yet, so not counted
    var unsure = 0           // the person didn't know either

    enum Result: String, Sendable {
        case found, missed, wronglyIncluded = "wrongly included", rightlyLeftOut = "rightly left out"
        case couldNotCheck = "could not check", notReviewed = "not reviewed", unsure
    }

    static func result(for photo: TrialPhoto) -> Result {
        if photo.firstPass.group == .unchecked { return .couldNotCheck }
        let isArchitecture: Bool
        switch photo.answer?.architecture {
        // The label screen is the closer look, so it wins over the grid.
        case .yes: isArchitecture = true
        case .no: isArchitecture = false
        case .unsure: return .unsure
        case nil:
            // Leaving a photo where it is only counts once it has been reviewed.
            guard photo.reviewed else { return .notReviewed }
            isArchitecture = photo.group == .likely
        }
        switch (photo.firstPass.group == .likely, isArchitecture) {
        case (true, true): return .found
        case (true, false): return .wronglyIncluded
        case (false, true): return .missed
        case (false, false): return .rightlyLeftOut
        }
    }

    init(_ photos: [TrialPhoto]) {
        for photo in photos {
            switch Self.result(for: photo) {
            case .found: found += 1
            case .missed: missed += 1
            case .wronglyIncluded: wronglyIncluded += 1
            case .rightlyLeftOut: rightlyLeftOut += 1
            case .couldNotCheck: couldNotCheck += 1
            case .notReviewed: notReviewed += 1
            case .unsure: unsure += 1
            }
        }
    }

    var counted: Int { found + missed + wronglyIncluded + rightlyLeftOut }
}

/// How well duplicates were found, judged by the person. It can't say how many
/// were missed: that would take looking for them by hand.
struct DuplicateScore: Equatable, Sendable {
    var right = 0, wrong = 0, notJudged = 0
    /// Of the right groups: was the suggested photo the one to keep?
    var keptSuggestion = 0, keptAnother = 0

    init(_ groups: [DuplicateGroup], _ kind: DuplicateGroup.Kind) {
        for group in groups where group.kind == kind {
            switch group.isRight {
            case nil: notJudged += 1
            case false?: wrong += 1
            case true?:
                right += 1
                if group.keep == group.suggested { keptSuggestion += 1 } else { keptAnother += 1 }
            }
        }
    }
}

/// How well a recogniser did, field by field.
struct RecogniserScore: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        var right = 0, partly = 0, wrong = 0, noAnswer = 0
        /// Wrong while saying "sure": the worst kind, counted on its own.
        var sureButWrong = 0
        var total: Int { right + partly + wrong + noAnswer }
    }

    var fields: [TrialField: Field] = [:]
    var photos = 0
    /// Left out because the answer was edited after the guess was seen.
    var changedAfterGuess = 0
    /// Answers outside the vocabulary, in the scored photos.
    var dropped = 0

    init(_ all: [TrialPhoto]) {
        for photo in all where photo.inTestSet {
            guard let verdicts = Self.verdicts(for: photo) else {
                if photo.guess?.isSample == false, photo.answerChangedAfterGuess == true { changedAfterGuess += 1 }
                continue
            }
            photos += 1
            dropped += photo.guess?.dropped?.count ?? 0
            for (field, verdict) in verdicts {
                var score = fields[field] ?? Field()
                switch verdict {
                case .right: score.right += 1
                case .partly: score.partly += 1
                case .noAnswer: score.noAnswer += 1
                case .wrong:
                    score.wrong += 1
                    if photo.guess?.facts[field]?.confidence == .sure { score.sureButWrong += 1 }
                }
                fields[field] = score
            }
        }
    }

    /// The verdict for every field the person filled in. nil when this photo
    /// can't be scored: no saved answer, no guess, or only a sample one.
    static func verdicts(for photo: TrialPhoto) -> [TrialField: TrialCompare.Verdict]? {
        guard let answer = photo.answer, answer.architecture == .yes,
              let guess = photo.guess, !guess.isSample,
              photo.answerChangedAfterGuess != true else { return nil }
        var out: [TrialField: TrialCompare.Verdict] = [:]
        for (field, right) in answer.values where field.isScored && !right.isEmpty {
            // An answer that had to be dropped is a wrong answer, not a missing one.
            let wasDropped = guess.facts[field] == nil && guess.dropped?.contains { $0.field == field } == true
            out[field] = wasDropped ? .wrong : TrialCompare.verdict(field, right: right, guess: guess.facts[field])
        }
        return out
    }
}
#endif
