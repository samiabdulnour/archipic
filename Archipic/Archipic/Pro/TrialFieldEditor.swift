#if DEBUG
import SwiftUI

/// Edits one field: chips for the fixed vocabulary, a text field for the rest,
/// and "I don't know", which is an answer too.
struct TrialFieldEditor: View {
    let field: TrialField
    @Binding var answer: TrialAnswer
    var offersUnknown = true

    private var options: [TagOption] { TrialVocabulary.options(for: field, given: answer.values) }
    private var isUnknown: Bool { answer.unknown.contains(field) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(field.title)).font(.subheadline.weight(.semibold))
            if field.isFixed {
                ChipGrid {
                    ForEach(options) { option in
                        TrialChip(label: option.label, selected: chosen.contains(option.id)) { tap(option.id) }
                    }
                    if offersUnknown { unknownChip }
                }
            } else {
                if !isUnknown {
                    TextField(LocalizedStringKey(field.title), text: text, axis: .vertical)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(Palette.tile, in: RoundedRectangle(cornerRadius: 12))
                }
                if offersUnknown { ChipGrid { unknownChip } }
            }
        }
        .padding(.vertical, 4)
    }

    private var chosen: [String] { answer.values[field] ?? [] }

    private var unknownChip: some View {
        TrialChip(label: "I don't know", selected: isUnknown) { answer.setUnknown(field, !isUnknown) }
    }

    private var text: Binding<String> {
        Binding(get: { chosen.first ?? "" }, set: { answer.set(field, to: $0.isEmpty ? [] : [$0]) })
    }

    private func tap(_ id: String) {
        if field.isMultiple {
            answer.set(field, to: chosen.contains(id) ? chosen.filter { $0 != id } : chosen + [id])
        } else {
            answer.set(field, to: chosen == [id] ? [] : [id])
        }
    }
}
#endif
