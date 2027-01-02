#if DEBUG
import SwiftUI

/// Settings for the recogniser, and a button to ask it about every labelled photo.
struct TrialRecogniserView: View {
    private let model = TrialModel.shared
    @State private var progress: Int?
    @State private var failed = 0

    private var recogniser: any PhotoRecogniser { TrialRecognisers.current }
    private var answered: [TrialPhoto] { model.labelled.filter { $0.guess != nil } }
    private var waiting: [TrialPhoto] { model.labelled.filter { $0.guess == nil } }

    var body: some View {
        Form {
            Section {
                if recogniser.isSample { SampleBanner() }
                LabeledContent("In use", value: recogniser.name)
            } footer: {
                Text("No real recogniser is connected yet. The sample gives made-up answers, so you can see how the screens work.")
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
            if !answered.isEmpty {
                Section {
                    ForEach(answered) { photo in
                        NavigationLink { TrialAnswerView(id: photo.id) } label: {
                            HStack(spacing: 12) {
                                TrialPicture(id: photo.id, maxPixel: 200).frame(width: 48, height: 48).clipped()
                                Text(photo.guess?.values.first(.building) ?? photo.guess?.values.first(.title) ?? "No name")
                            }
                        }
                    }
                } header: { TrialHeader("Answers") }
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
