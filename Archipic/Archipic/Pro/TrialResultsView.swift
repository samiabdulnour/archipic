#if DEBUG
import SwiftUI

/// The scores so far, and the table to share.
struct TrialResultsView: View {
    private let model = TrialModel.shared

    var body: some View {
        Form {
            firstPassSection
            duplicateSection("Same picture", .same)
            duplicateSection("Similar shots", .similar)
            recogniserSection
            Section {
                ShareLink(item: TrialCSVFile(photos: model.photos, duplicates: model.duplicates), preview: SharePreview("Archipic Pro trial.csv")) {
                    Text("Share as a table (CSV)")
                }
                .disabled(model.photos.isEmpty)
            } footer: {
                Text("Your labels and the scores, one row per photo. No pictures and no locations. Names you typed and the day each photo was taken are in it.")
            }
        }
        .trialForm("Results")
    }

    private var firstPassSection: some View {
        let score = FirstPassScore(model.photos)
        return Section {
            CountRow("Found", score.found)
            CountRow("Missed", score.missed)
            CountRow("Wrongly included", score.wronglyIncluded)
            CountRow("Rightly left out", score.rightlyLeftOut)
            if score.couldNotCheck > 0 { CountRow("Couldn't check", score.couldNotCheck) }
            if score.unsure > 0 { CountRow("You weren't sure", score.unsure) }
            if score.notReviewed > 0 { CountRow("Not checked by you yet", score.notReviewed) }
        } header: { TrialHeader("First pass on the phone") } footer: {
            if score.found + score.missed > 0 {
                Text("It found \(score.found) of \(score.found + score.missed) architecture photos. Only photos you have checked count.")
            } else {
                Text("Only photos you have checked count. Use \"The rest is right\" in step 1 once the groups are correct.")
            }
        }
    }

    private func duplicateSection(_ title: LocalizedStringKey, _ kind: DuplicateGroup.Kind) -> some View {
        let score = DuplicateScore(model.duplicates, kind)
        return Section {
            CountRow("Groups that are right", score.right)
            CountRow("Groups that are wrong", score.wrong)
            CountRow("Not judged by you yet", score.notJudged)
            if score.right > 0 {
                CountRow("You keep the suggested photo", score.keptSuggestion)
                CountRow("You keep another one", score.keptAnother)
            }
        } header: { TrialHeader(title) } footer: {
            if kind == .similar { Text("Duplicates the phone didn't find aren't counted here.") }
        }
    }

    @ViewBuilder private var recogniserSection: some View {
        let score = RecogniserScore(model.photos)
        if score.photos == 0 {
            Section {
                Text("No recogniser connected yet")
            } header: { TrialHeader("Recogniser") } footer: {
                Text("Sample answers are made up, so they are never scored.")
            }
        } else {
            ForEach(TrialField.allCases.filter { score.fields[$0] != nil }) { field in
                if let result = score.fields[field] {
                    Section {
                        CountRow("Right", result.right)
                        CountRow("Partly right", result.partly)
                        CountRow("Wrong", result.wrong)
                        CountRow("Wrong, but said it was sure", result.sureButWrong)
                        CountRow("No answer", result.noAnswer)
                    } header: { TrialHeader(LocalizedStringKey(field.title)) }
                }
            }
            Section {
                CountRow("Answers that aren't in Archipic's vocabulary", score.dropped)
                CountRow("Photos left out: changed after seeing the guess", score.changedAfterGuess)
            }
        }
    }
}
#endif
