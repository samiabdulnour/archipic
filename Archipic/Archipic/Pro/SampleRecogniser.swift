#if DEBUG
import Foundation

/// Stands in until a real recogniser is connected. It doesn't look at the photo:
/// it hands out one of three made-up answers, so every kind of answer can be tried
/// and nobody takes it for recognition. There are no web addresses in it, because
/// a made-up address could belong to someone.
struct SampleRecogniser: PhotoRecogniser {
    let name = "Sample answers"
    let isSample = true

    func recognise(_ input: RecogniserInput) async throws -> TrialGuess {
        // The file size picks the answer: always the same one for the same photo.
        let tags = [Self.building, Self.element, Self.graphic][input.jpeg.count % 3]
        return TrialGuess(recogniser: name, isSample: true,
                          facts: tags.merging(Self.facts) { tag, _ in tag },
                          evidence: "Sample evidence. Nothing in this photo was looked at.")
    }

    private static func fact(_ value: String..., sure: TrialFact.Confidence = .possibly, from sources: [String] = []) -> TrialFact {
        TrialFact(value: value, confidence: sure, sources: sources)
    }

    private static let building: [TrialField: TrialFact] = [
        .type: fact("building", sure: .sure),
        .typology: fact("Public"),
        .room: fact("library"),
        // The second one isn't in the vocabulary, to show that it gets dropped.
        .concepts: fact("light", "Sample concept"),
        .place: fact("Sample town"),
    ]
    private static let element: [TrialField: TrialFact] = [
        .type: fact("element", sure: .sure),
        .elementCategory: fact("Vertical"),
        .element: fact("Stair"),
        .materials: fact("Concrete", "Timber"),
        .colors: fact("grey"),
        .place: fact("Sample town"),
    ]
    private static let graphic: [TrialField: TrialFact] = [
        .type: fact("graphic", sure: .sure),
        .graphicKind: fact("plan"),
        .visual: fact("Minimal", "Geometric"),
        .title: fact("Sample title"),
        .creator: fact("Sample creator"),
        .year: fact("0000"),
        .source: fact("Sample publisher"),
        .place: fact("Sample town"),
    ]
    private static let facts: [TrialField: TrialFact] = [
        .building: fact("Sample building", from: ["Sample source"]),
        .architect: fact("Sample architect", from: ["Sample source"]),
        .builder: fact("Sample builder"),
        .client: TrialFact(value: [], confidence: .unknown),
        .yearBuilt: fact("0000"),
        .laterChanges: fact("Sample change, year 0000"),
        .style: fact("Sample style"),
        .summary: fact("Sample summary. A real recogniser would describe the building here, in two or three sentences."),
    ]
}
#endif
