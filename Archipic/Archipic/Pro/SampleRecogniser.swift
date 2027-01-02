#if DEBUG
import Foundation

/// Stands in until a real recogniser is connected. It doesn't look at the photo:
/// every answer is the same made-up text, so nobody takes it for recognition.
struct SampleRecogniser: PhotoRecogniser {
    let name = "Sample answers"
    let isSample = true

    func recognise(_ input: RecogniserInput) async throws -> TrialGuess {
        TrialGuess(recogniser: name, isSample: true, facts: [
            .type: TrialFact(value: ["building"], confidence: .sure),
            .typology: TrialFact(value: ["Public"], confidence: .possibly),
            .building: TrialFact(value: ["Sample building"], confidence: .possibly),
            .architect: TrialFact(value: ["Sample architect"], confidence: .unknown),
            .summary: TrialFact(value: ["Sample context. A real recogniser would describe the building here."],
                                confidence: .possibly),
        ], evidence: "Sample evidence. Nothing in this photo was looked at.")
    }
}
#endif
