#if DEBUG
import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// The table to share: one row per photo with the labels and how each was
/// scored. No pictures, no coordinates, no Photos identifiers. Sample answers
/// are left out, so nobody can mistake them for results.
enum TrialCSV {
    static func text(_ photos: [TrialPhoto], duplicates: [DuplicateGroup] = []) -> String {
        let fields = TrialField.allCases.filter(\.isScored)
        var header = ["photo", "day taken", "first pass", "first pass confidence", "first pass label",
                      "person in photo", "same picture group", "same picture judged", "same picture keep",
                      "similar shots group", "similar shots judged", "similar shots keep", "moved by you to", "first pass result", "in test set", "architecture"]
        header += fields.map { "right \($0.title.lowercased())" }
        header.append("recogniser")
        for field in TrialField.allCases {
            let name = field.title.lowercased()
            header += ["guessed \(name)", "\(name) confidence"]
            if field.isScored { header.append("\(name) result") }
        }

        header.append("guesses not in vocabulary")

        var rows = [header]
        for (number, photo) in photos.enumerated() {
            var row = [String(number + 1),
                       photo.takenAt?.formatted(.iso8601.year().month().day()) ?? "",
                       photo.firstPass.group.rawValue,
                       // Fixed format, so a comma-decimal language doesn't change it.
                       String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), photo.firstPass.confidence),
                       photo.firstPass.label ?? "",
                       photo.people.rawValue]
            for kind in [DuplicateGroup.Kind.same, .similar] { row += cells(photo.id, in: duplicates, kind) }
            row += [photo.movedTo?.rawValue ?? "",
                       FirstPassScore.result(for: photo).rawValue,
                       photo.inTestSet ? "yes" : "no",
                       photo.answer?.architecture?.rawValue ?? ""]
            row += fields.map { field in
                guard let answer = photo.answer else { return "" }
                return answer.unknown.contains(field) ? "I don't know" : TrialVocabulary.text(field, in: answer.values)
            }
            // A guess is only listed once the right answer is in, and never a sample.
            let guess = photo.answer != nil && photo.guess?.isSample == false ? photo.guess : nil
            let verdicts = RecogniserScore.verdicts(for: photo) ?? [:]
            row.append(guess?.recogniser ?? "")
            for field in TrialField.allCases {
                row.append(guess.map { TrialVocabulary.text(field, in: $0.values) } ?? "")
                row.append(guess?.facts[field]?.confidence.rawValue ?? "")
                if field.isScored { row.append(verdicts[field]?.rawValue ?? "") }
            }
            row.append((guess?.dropped ?? []).map { "\($0.field.title.lowercased()): \($0.value)" }.joined(separator: "; "))
            rows.append(row)
        }
        return rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// The number of the photo's group, whether the group is right, and whether
    /// this is the one to keep ("phone", "you" or both).
    private static func cells(_ id: String, in groups: [DuplicateGroup], _ kind: DuplicateGroup.Kind) -> [String] {
        let all = groups.filter { $0.kind == kind }
        guard let n = all.firstIndex(where: { $0.members.contains(id) }) else { return ["", "", ""] }
        let group = all[n]
        let keep = [group.suggested == id ? "phone" : nil,
                    group.isRight == true && group.keep == id ? "you" : nil].compactMap { $0 }
        return [String(n + 1), group.isRight.map { $0 ? "right" : "wrong" } ?? "", keep.joined(separator: " + ")]
    }

    /// Quotes a cell so commas and line breaks inside it stay inside it. A cell
    /// starting with = + - @ would run as a formula in Excel, so those get a '.
    static func cell(_ value: String) -> String {
        var v = value
        if let first = v.first, "=+-@\t\r".contains(first) { v = "'" + v }
        guard v.contains(where: { ",\"\n\r\r\n;".contains($0) }) else { return v }
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// Lets the share sheet make the file at the moment it is shared.
struct TrialCSVFile: Transferable {
    let photos: [TrialPhoto]
    let duplicates: [DuplicateGroup]
    static var transferRepresentation: some TransferRepresentation {
        // The mark at the start tells Excel the accents are UTF-8.
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            Data(("\u{FEFF}" + TrialCSV.text(file.photos, duplicates: file.duplicates)).utf8)
        }
        .suggestedFileName("Archipic Pro trial.csv")
    }
}
#endif
