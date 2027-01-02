#if DEBUG
import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// The table to share: one row per photo with the labels and how each was
/// scored. No pictures, no coordinates, no Photos identifiers. Sample answers
/// are left out, so nobody can mistake them for results.
enum TrialCSV {
    static func text(_ photos: [TrialPhoto]) -> String {
        let fields = TrialField.allCases.filter(\.isScored)
        var header = ["photo", "day taken", "first pass", "first pass confidence", "first pass label",
                      "person in photo", "moved by you to", "first pass result", "in test set", "architecture"]
        header += fields.map { "right \($0.title.lowercased())" }
        header.append("recogniser")
        for field in TrialField.allCases {
            let name = field.title.lowercased()
            header += ["guessed \(name)", "\(name) confidence"]
            if field.isScored { header.append("\(name) result") }
        }

        var rows = [header]
        for (number, photo) in photos.enumerated() {
            var row = [String(number + 1),
                       photo.takenAt?.formatted(.iso8601.year().month().day()) ?? "",
                       photo.firstPass.group.rawValue,
                       // Fixed format, so a comma-decimal language doesn't change it.
                       String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), photo.firstPass.confidence),
                       photo.firstPass.label ?? "",
                       photo.people.rawValue,
                       photo.movedTo?.rawValue ?? "",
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
            rows.append(row)
        }
        return rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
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
    static var transferRepresentation: some TransferRepresentation {
        // The mark at the start tells Excel the accents are UTF-8.
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            Data(("\u{FEFF}" + TrialCSV.text(file.photos)).utf8)
        }
        .suggestedFileName("Archipic Pro trial.csv")
    }
}
#endif
