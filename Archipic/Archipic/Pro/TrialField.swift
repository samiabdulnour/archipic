#if DEBUG
import Foundation

/// Everything a recogniser could fill in, as one flat list.
///
/// The first group mirrors the tag options in `HumanTags`. The second group is
/// facts about the building. Having one list means the label screen, the scores
/// and the CSV all treat a field the same way, instead of each naming all 23.
enum TrialField: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Sendable {
    // Tag options
    case type
    case typology, room, concepts
    case elementCategory, element, materials, colors
    case graphicKind, visual, title, creator, year, source
    case place
    // Facts about the building
    case building, architect, builder, client, yearBuilt, laterChanges, style, summary

    var id: String { rawValue }

    /// The building's own facts, as opposed to tag options.
    static let facts: [TrialField] = [
        .building, .architect, .builder, .client, .yearBuilt, .laterChanges, .style, .summary,
    ]

    /// The short part of the label screen. Everything else is behind "Add more".
    static func required(for type: String?) -> [TrialField] {
        switch type {
        case "building": return [.typology, .building]
        case "element":  return [.elementCategory, .element, .building]
        case "graphic":  return [.graphicKind, .building]
        default:         return [.building]
        }
    }

    /// Behind "Add more" on the label screen: everything else that can be scored.
    static func optional(for type: String?) -> [TrialField] {
        (tagOptions(for: type) + facts).filter {
            $0 != .type && $0.isScored && !required(for: type).contains($0)
        }
    }

    /// The tag options that make sense for a type, in the order they're shown.
    static func tagOptions(for type: String?) -> [TrialField] {
        switch type {
        case "building": return [.type, .typology, .room, .concepts, .place]
        case "element":  return [.type, .elementCategory, .element, .materials, .colors, .place]
        case "graphic":  return [.type, .graphicKind, .visual, .title, .creator, .year, .source, .place]
        default:         return [.type, .place]
        }
    }

    /// True when the answer must come from `TagVocab`, never free text.
    var isFixed: Bool {
        switch self {
        case .type, .typology, .room, .concepts, .elementCategory, .element,
             .materials, .colors, .graphicKind, .visual: return true
        default: return false
        }
    }

    /// True when several answers can be right at once.
    var isMultiple: Bool {
        switch self {
        case .concepts, .materials, .colors, .visual: return true
        default: return false
        }
    }

    /// Sentences can't be marked right or wrong by comparing letters.
    var isScored: Bool { self != .laterChanges && self != .summary }

    /// Shown to the person, and used as the plain name in the CSV.
    var title: String {
        switch self {
        case .type: return "Type"
        case .typology: return "Typology"
        case .room: return "Room"
        case .concepts: return "Concepts"
        case .elementCategory: return "Element category"
        case .element: return "Element"
        case .materials: return "Materials"
        case .colors: return "Colours"
        case .graphicKind: return "Kind of graphic"
        case .visual: return "Visual"
        case .title: return "Title"
        case .creator: return "Creator"
        case .year: return "Year"
        case .source: return "Source"
        case .place: return "Place"
        case .building: return "Building or work"
        case .architect: return "Architect"
        case .builder: return "Builder"
        case .client: return "Client"
        case .yearBuilt: return "Year built"
        case .laterChanges: return "Later changes"
        case .style: return "Style"
        case .summary: return "Summary"
        }
    }
}

/// A set of answers. Every field holds a list, because some allow several; a
/// field with one answer simply has a list of one, and a missing field is empty.
typealias TrialValues = [TrialField: [String]]

extension Dictionary where Key == TrialField, Value == [String] {
    /// The single answer of a field, or nil.
    func first(_ field: TrialField) -> String? {
        guard let value = self[field]?.first, !value.isEmpty else { return nil }
        return value
    }

    /// Change a field and clear the ones that depended on its old answer, so a
    /// drawing can't keep a hidden typology or an office keep a hidden bedroom.
    mutating func set(_ field: TrialField, to value: [String]) {
        guard (self[field] ?? []) != value else { return }
        self[field] = value.isEmpty ? nil : value
        switch field {
        case .type:
            let kept = Set(TrialField.tagOptions(for: first(.type)) + TrialField.facts)
            for other in keys where !kept.contains(other) { self[other] = nil }
        case .typology:
            if let room = first(.room),
               !TrialVocabulary.options(for: .room, given: self).contains(where: { $0.id == room }) {
                self[.room] = nil
            }
        case .elementCategory:
            self[.element] = nil
        default: break
        }
    }
}
#endif
