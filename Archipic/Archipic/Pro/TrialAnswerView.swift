#if DEBUG
import SwiftUI

/// Everything the recogniser filled in for one photo, as suggestions. Each can be
/// accepted, edited or cleared. Decisions are saved in the trial's own file only.
struct TrialAnswerView: View {
    let id: String
    private let model = TrialModel.shared
    @State private var isAsking = false
    @State private var failed = false
    @State private var editing: TrialField?

    var body: some View {
        Form {
            if let photo = model.photo(id), photo.answer != nil {
                Section {
                    TrialPicture(id: id, maxPixel: 1400, fills: false)
                        .frame(height: 220).listRowInsets(EdgeInsets()).accessibilityLabel("The photo")
                }
                if let guess = photo.guess { suggestion(photo, guess) } else { waiting }
            }
        }
        .trialForm("Suggestion")
        .task { if model.photo(id)?.guess == nil { await ask() } }
        .onDisappear { model.save() }
        .sheet(item: $editing) { field in
            if let photo = model.photo(id) {
                TrialEditSheet(field: field, values: TrialSuggestion.shown(photo)) { model.confirm(id, field, $0, .edited) }
            }
        }
    }

    @ViewBuilder private var waiting: some View {
        Section {
            if isAsking { ProgressView() }
            if failed {
                Text("No answer. Try again later.")
                Button("Try again") { Task { await ask() } }
            }
        }
    }

    private func ask() async {
        guard !isAsking else { return }
        isAsking = true
        failed = false
        do { try await model.recognise(id) } catch { failed = true }
        isAsking = false
    }

    // MARK: The answer

    @ViewBuilder private func suggestion(_ photo: TrialPhoto, _ guess: TrialGuess) -> some View {
        let type = TrialSuggestion.shown(photo).first(.type)
        Section {
            if guess.isSample { SampleBanner() }
            Button("Accept all") { model.acceptAll(id) }
                .disabled(TrialSuggestion.acceptingAll(in: photo) == (photo.confirmed ?? [:]))
        } footer: {
            Text("These are suggestions, not facts. What you accept is saved in this trial only. Your archive doesn't change.")
        }
        Section { ForEach(TrialField.tagOptions(for: type)) { row($0, photo) } } header: { TrialHeader("Tags") }
        Section { ForEach(TrialField.facts) { row($0, photo) } } header: { TrialHeader("About the building") }
        Section { Text(guess.evidence) } header: { TrialHeader("Why it thinks so") }
        if let dropped = guess.dropped, !dropped.isEmpty {
            Section {
                ForEach(dropped, id: \.self) { item in
                    LabeledContent { Text(item.value) } label: { Text(LocalizedStringKey(item.field.title)) }
                }
            } header: { TrialHeader("Left out") } footer: {
                Text("Not in Archipic's vocabulary, or not for this type. Counted as mistakes.")
            }
        }
    }

    private func row(_ field: TrialField, _ photo: TrialPhoto) -> some View {
        let fact = photo.guess?.facts[field]
        let decision = photo.confirmed?[field]
        let text = TrialVocabulary.text(field, in: TrialSuggestion.shown(photo))
        let canAccept = decision == nil && TrialSuggestion.canAccept(field, in: photo)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(LocalizedStringKey(field.title)).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                status(decision, fact, canAccept: canAccept)
            }
            Text(text.isEmpty ? "–" : text)
                .foregroundStyle(decision == nil ? Palette.ink2 : Palette.ink)
            // Confidence and source belong to the guess, not to what the person typed.
            if let fact, !fact.value.isEmpty, decision == nil || decision?.how == .accepted {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(fact.confidence.title))
                    if TrialField.facts.contains(field) {
                        if fact.sources.isEmpty { Label("Unconfirmed: no source", systemImage: "questionmark.circle") }
                        else { Text("Source: \(fact.sources.joined(separator: ", "))") }
                    }
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
            // In a Form, plain buttons would all fire together when the row is tapped.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { buttons(field, fact, decision, canAccept, isEmpty: text.isEmpty) }
                VStack(alignment: .leading, spacing: 8) { buttons(field, fact, decision, canAccept, isEmpty: text.isEmpty) }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .padding(.top, 2)
        }
        .padding(.vertical, 2)
        // Otherwise the line starts under the first label with an icon.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    @ViewBuilder private func buttons(_ field: TrialField, _ fact: TrialFact?, _ decision: TrialConfirmed?,
                                      _ canAccept: Bool, isEmpty: Bool) -> some View {
        if canAccept { Button("Accept") { model.confirm(id, field, fact?.value ?? [], .accepted) } }
        Button("Edit") { editing = field }
        if !isEmpty { Button("Clear") { model.confirm(id, field, [], .cleared) } }
        if decision != nil { Button("Undo") { model.undo(id, field) } }
    }

    @ViewBuilder private func status(_ decision: TrialConfirmed?, _ fact: TrialFact?, canAccept: Bool) -> some View {
        switch decision?.how {
        case .accepted: Label("Accepted", systemImage: "checkmark").font(.footnote).foregroundStyle(Palette.ink)
        case .edited: Label("Edited by you", systemImage: "pencil").font(.footnote).foregroundStyle(Palette.ink)
        case .cleared: Label("Cleared", systemImage: "xmark").font(.footnote).foregroundStyle(Palette.ink)
        case nil:
            // A room can stop fitting once the typology is cleared or changed.
            let misfit = !canAccept && fact?.value.isEmpty == false && fact?.confidence != .unknown
            Text(misfit ? "Doesn't fit your other tags" : canAccept ? "Suggestion" : "No suggestion")
                .font(.footnote).foregroundStyle(Palette.ink3)
        }
    }
}

/// Changes one field. Nothing is kept until "Save".
private struct TrialEditSheet: View {
    let field: TrialField
    let save: ([String]) -> Void
    @State private var answer: TrialAnswer
    @Environment(\.dismiss) private var dismiss

    init(field: TrialField, values: TrialValues, save: @escaping ([String]) -> Void) {
        self.field = field
        self.save = save
        _answer = State(initialValue: TrialAnswer(architecture: .yes, values: values))
    }

    var body: some View {
        NavigationStack {
            Form { TrialFieldEditor(field: field, answer: $answer, offersUnknown: false) }
                .trialForm(LocalizedStringKey(field.title))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save(answer.values[field] ?? []); dismiss() }
                    }
                }
        }
        .tint(Palette.coral)
    }
}
#endif
