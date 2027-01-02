#if DEBUG
import SwiftUI

/// The groups found during the scan, side by side, to judge. Looking only:
/// nothing in Photos is removed or changed.
struct TrialDuplicatesView: View {
    private let model = TrialModel.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Nothing is deleted or changed in Photos. Removing duplicates comes later.")
                    .font(.subheadline)
                if let n = model.data.notCompared, n > 0 {
                    Label("\(n) photos couldn't be compared.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                }
                section("Same picture", "Copies of one picture, also when saved again or made smaller.",
                        "No copies found.", .same)
                section("Similar shots", "Different photos of the same thing, taken within ten minutes. Not duplicates, but you may want only the best one.",
                        "No similar shots found.", .similar)
            }
            .padding(16)
            .readableWidth()
        }
        .trialForm("Duplicates")
        .onDisappear { model.save() }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ about: LocalizedStringKey,
                                      _ empty: LocalizedStringKey, _ kind: DuplicateGroup.Kind) -> some View {
        let groups = model.duplicates.filter { $0.kind == kind }
        VStack(alignment: .leading, spacing: 4) {
            TrialHeader(title).accessibilityAddTraits(.isHeader)
            Text(groups.isEmpty ? empty : about).font(.footnote).foregroundStyle(Palette.ink2)
        }
        .padding(.top, 16)
        ForEach(groups) { DuplicateCard(group: $0) }
    }
}

private struct DuplicateCard: View {
    let group: DuplicateGroup
    private let model = TrialModel.shared
    @ScaledMetric private var side: CGFloat = 130

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(group.members.enumerated()), id: \.element) { n, id in
                        Button { model.judge(group.id) { $0.kept = id == $0.suggested ? nil : id } } label: {
                            picture(id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo \(n + 1) of \(group.members.count)")
                        .accessibilityHint("Keeps this one")
                        .accessibilityAddTraits(id == group.keep ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)

            Text(group.kept == nil ? reason : "You would keep the photo you tapped.")
                .font(.footnote).foregroundStyle(Palette.ink2)
            Text(group.kind == .same ? "Are these the same picture?" : "Do these show the same thing?")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                answer("Yes", true)
                answer("No", false)
            }
        }
        .padding(12)
        .background(Palette.paperElev, in: RoundedRectangle(cornerRadius: 12))
    }

    private func picture(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TrialPicture(id: id, maxPixel: 500, fills: false)
                .frame(width: min(side, 220), height: min(side, 220))
                .overlay { if id == group.keep { Rectangle().strokeBorder(Palette.coral, lineWidth: 3) } }
            if id == group.keep { Label("Keep", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.coral) }
            if let taken = model.photo(id)?.takenAt {
                Text(taken.formatted(date: .abbreviated, time: .standard)).foregroundStyle(Palette.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: min(side, 220), alignment: .leading)
            }
        }
        .font(.caption)
        .contentShape(Rectangle())
    }

    private func answer(_ label: String, _ value: Bool) -> some View {
        TrialChip(label: label, selected: group.isRight == value) {
            model.judge(group.id) { $0.isRight = $0.isRight == value ? nil : value }
        }
    }

    private var reason: LocalizedStringKey {
        switch group.reason {
        case .favourite: return "Suggested because it's a favourite. Tap another photo to keep that one."
        case .largest: return "Suggested because it has the most detail (highest resolution). Tap another photo to keep that one."
        case .sharpest: return "Suggested because it's among the sharpest. Tap another photo to keep that one."
        case .earliest: return "Suggested because it was taken first. Otherwise they are equal. Tap another photo to keep that one."
        }
    }
}
#endif
