#if DEBUG
import SwiftUI

/// Settings for the recogniser, and a button to ask it about every labelled photo.
struct TrialRecogniserView: View {
    private let model = TrialModel.shared
    @State private var progress: Int?
    @State private var failed = 0

    private var recogniser: any PhotoRecogniser { TrialRecognisers.current }
    private var waiting: [TrialPhoto] { model.labelled.filter { $0.guess == nil } }

    var body: some View {
        Form {
            Section {
                if recogniser.isSample { SampleBanner() }
                LabeledContent("In use", value: recogniser.name)
            } footer: {
                Text("No real recogniser is connected yet. The sample gives the same made-up answer for every photo, so you can see how the screens work.")
            }
            Section {
                Toggle("Send location", isOn: Binding(get: { model.data.sendLocation }, set: { model.setSendLocation($0) }))
                    .tint(Palette.coral)
            } footer: {
                Text("Nothing is sent yet. Once a recogniser is connected, this decides whether it also gets to know where a photo was taken. That helps it name buildings.")
            }
            Section {
                if let progress {
                    HStack { ProgressView(); Text("\(progress) left").monospacedDigit().padding(.leading, 8) }
                } else {
                    Button("Get answers for labelled photos") { Task { await run() } }
                        .disabled(waiting.isEmpty)
                }
                CountRow("Labelled, no answer yet", waiting.count)
            } footer: {
                if failed > 0 { Text("\(failed) photos got no answer. Try again later.") }
                else { Text("Only photos with a saved right answer are included.") }
            }
        }
        .trialForm("Recogniser")
    }

    private func run() async {
        failed = 0
        let ids = waiting.map(\.id)
        for (i, id) in ids.enumerated() {
            progress = ids.count - i
            do { try await model.recognise(id) } catch { failed += 1 }
        }
        progress = nil
    }
}

/// What the recogniser says about one photo. Only put on screen once the right
/// answer is saved.
struct TrialGuessSection: View {
    let photo: TrialPhoto
    private let model = TrialModel.shared
    @State private var isAsking = false
    @State private var failed = false

    var body: some View {
        Section {
            if let guess = photo.guess {
                if guess.isSample { SampleBanner() }
                ForEach(TrialField.allCases.filter { guess.facts[$0] != nil }) { field in
                    if let fact = guess.facts[field] {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey(field.title)).font(.footnote).foregroundStyle(.secondary)
                            Text(TrialVocabulary.text(field, in: guess.values))
                            Text(LocalizedStringKey(fact.confidence.title)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Why").font(.footnote).foregroundStyle(.secondary)
                    Text(guess.evidence)
                }
            } else if isAsking {
                ProgressView()
            } else {
                Button("Show the recogniser's answer") { ask() }
                if failed { Text("No answer. Try again later.").foregroundStyle(.secondary) }
            }
        } header: { TrialHeader("Recogniser") }
    }

    private func ask() {
        isAsking = true
        failed = false
        Task {
            do { try await model.recognise(photo.id) } catch { failed = true }
            isAsking = false
        }
    }
}

extension TrialFact.Confidence {
    var title: String {
        switch self {
        case .sure: return "Sure"
        case .possibly: return "Possibly"
        case .unknown: return "Doesn't know"
        }
    }
}
#endif
