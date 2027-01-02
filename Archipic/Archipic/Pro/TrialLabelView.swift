#if DEBUG
import SwiftUI

/// One photo of the test set at a time: what is it really? Every tap is kept, so
/// quitting halfway loses nothing, and it opens again on the same photo.
struct TrialLabelView: View {
    private let model = TrialModel.shared
    @State private var current: String?

    var body: some View {
        Group {
            if let current, let photo = model.photo(current) {
                TrialLabelForm(photo: photo, position: position, total: ids.count,
                               goBack: step(-1), goOn: step(1))
                    .id(current)        // a fresh form for each photo
            } else {
                ContentUnavailableView("No photos chosen", systemImage: "photo.on.rectangle",
                                       description: Text("Choose photos for the test set first."))
            }
        }
        .trialForm("Right answers")
        .onAppear {
            guard current == nil else { return }
            // Carry on where it stopped, or else at the first photo without an answer.
            let resume = model.data.labelling.flatMap { ids.contains($0) ? $0 : nil }
            current = resume ?? model.testSet.first { $0.answer == nil }?.id ?? ids.first
        }
        .onChange(of: current) { _, now in model.setLabelling(now) }
        .onDisappear { model.save() }
    }

    private var ids: [String] { model.testSet.map(\.id) }
    private var position: Int { (ids.firstIndex { $0 == current } ?? 0) + 1 }

    /// Moves to the photo before or after, or nil when there isn't one.
    private func step(_ by: Int) -> (() -> Void)? {
        let target = position - 1 + by
        guard ids.indices.contains(target) else { return nil }
        let id = ids[target]
        return { current = id }
    }
}

private struct TrialLabelForm: View {
    let photo: TrialPhoto
    let position: Int
    let total: Int
    let goBack: (() -> Void)?
    let goOn: (() -> Void)?

    private let model = TrialModel.shared
    @State private var answer: TrialAnswer
    @State private var showsMore = false

    init(photo: TrialPhoto, position: Int, total: Int, goBack: (() -> Void)?, goOn: (() -> Void)?) {
        self.photo = photo; self.position = position; self.total = total
        self.goBack = goBack; self.goOn = goOn
        _answer = State(initialValue: photo.draft ?? photo.answer ?? TrialAnswer())
    }

    private var isSaved: Bool { photo.answer == answer }

    /// The answer, kept as a draft in the same step as every change. (`onChange`
    /// can skip one when letters come in very fast, and then the last is lost.)
    private var kept: Binding<TrialAnswer> {
        Binding(get: { answer }, set: { new in
            answer = new
            model.saveDraft(photo.id, new == photo.answer ? nil : new)
        })
    }

    var body: some View {
        Form {
            Section {
                TrialPicture(id: photo.id, maxPixel: 1400, fills: false)
                    .frame(height: 260)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Photo \(position) of \(total)")
            } footer: {
                Text("Photo \(position) of \(total)").monospacedDigit()
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Is it architecture?").font(.subheadline.weight(.semibold))
                    ChipGrid {
                        architectureChip("Yes", .yes)
                        architectureChip("No", .no)
                        architectureChip("I don't know", .unsure)
                    }
                }
                .padding(.vertical, 4)
                if answer.architecture == .yes {
                    TrialFieldEditor(field: .type, answer: kept)
                    ForEach(TrialField.required(for: answer.values.first(.type))) { field in
                        // The parts of a category only make sense once there is a category.
                        if field != .element || answer.values.first(.elementCategory) != nil {
                            TrialFieldEditor(field: field, answer: kept)
                        }
                    }
                    DisclosureGroup(isExpanded: $showsMore) {
                        ForEach(TrialField.optional(for: answer.values.first(.type))) { field in
                            // Rooms depend on the typology, and some have none.
                            if !field.isFixed || !TrialVocabulary.options(for: field, given: answer.values).isEmpty {
                                TrialFieldEditor(field: field, answer: kept)
                            }
                        }
                    } label: { Text("Add more") }
                }
            } header: { TrialHeader("The right answer") } footer: {
                Text("Buildings, parts of buildings, and drawings or models of them all count as architecture. Fields you leave empty aren't scored.")
            }

            Section {
                Button(isSaved ? "Saved" : "Save answer") { model.saveAnswer(photo.id, answer) }
                    .disabled(isSaved || answer.architecture == nil)
            }

            // Only after saving, so the guess can't influence the answer.
            if photo.answer != nil {
                Section {
                    NavigationLink { TrialAnswerView(id: photo.id) } label: { Text("See the recogniser's answer") }
                } footer: {
                    Text("If you change your answer after seeing it, this photo no longer counts in the scores.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button("Back") { goBack?() }.disabled(goBack == nil)
                Spacer()
                Button(photo.answer == nil ? "Skip" : "Next") { goOn?() }.disabled(goOn == nil)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Palette.paper)
            .overlay(alignment: .top) { Palette.hairline.frame(height: 0.5) }
        }
    }

    private func architectureChip(_ label: String, _ value: TrialAnswer.Architecture) -> some View {
        TrialChip(label: label, selected: answer.architecture == value) { kept.wrappedValue.architecture = value }
    }
}
#endif
