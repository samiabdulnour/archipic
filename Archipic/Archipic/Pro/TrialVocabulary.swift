#if DEBUG
import Foundation

/// Connects the trial's fields to the app's own `TagVocab`. It only reads the
/// vocabulary. Nothing here can add a word to it.
enum TrialVocabulary {
    /// The allowed answers for a field. Some depend on an earlier answer: the
    /// rooms of an office are not the rooms of a house.
    static func options(for field: TrialField, given values: TrialValues) -> [TagOption] {
        func plain(_ names: [String]) -> [TagOption] { names.map { TagOption($0, $0) } }
        switch field {
        case .type:            return TagVocab.types
        case .typology:        return plain(TagVocab.typology)
        case .room:            return TagVocab.roomsFor(values.first(.typology) ?? "")
        case .concepts:        return TagVocab.concepts
        case .elementCategory: return plain(TagVocab.elementCategories.map { $0.category })
        case .element:         return plain(TagVocab.elementItems(for: values.first(.elementCategory) ?? ""))
        case .materials:       return plain(TagVocab.materials)
        case .colors:          return TagVocab.colors.map { TagOption($0.id, $0.label) }
        case .graphicKind:     return TagVocab.graphicKinds
        case .visual:          return plain(TagVocab.visual)
        default:               return []
        }
    }

    /// The word a person reads for a stored answer, e.g. "building" → "Building".
    static func label(_ value: String, for field: TrialField, given values: TrialValues) -> String {
        options(for: field, given: values).first { $0.id == value }?.label ?? value
    }

    static func text(_ field: TrialField, in values: TrialValues) -> String {
        (values[field] ?? []).map { label($0, for: field, given: values) }.joined(separator: ", ")
    }
}
#endif
