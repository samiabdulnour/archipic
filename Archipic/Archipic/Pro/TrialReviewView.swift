#if DEBUG
import SwiftUI

/// Every scanned photo, in its group. In "Sort", a tap moves a photo to the other
/// group. In "Choose", a tap puts it in the test set. Nothing is chosen beforehand.
struct TrialReviewView: View {
    private enum Mode: Hashable { case sort, choose }

    private let model = TrialModel.shared
    @State private var mode = Mode.sort
    @State private var askAbout: TrialPhoto?
    @ScaledMetric private var tile: CGFloat = 104

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(tile, 170)), spacing: 4)],
                      alignment: .leading, spacing: 4) {
                group("Likely architecture", .likely)
                group("Probably not", .unlikely)
                group("Couldn't check", .unchecked)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .top, spacing: 0) { controls }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("Check the scan")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("There may be a person in this photo. Add it anyway?",
                            isPresented: Binding(get: { askAbout != nil }, set: { if !$0 { askAbout = nil } }),
                            titleVisibility: .visible, presenting: askAbout) { photo in
            Button("Add to the test set") { model.setInTestSet(photo.id, true) }
        } message: { _ in
            Text("A recogniser connected later would get to see this photo.")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Tapping a photo", selection: $mode) {
                Text("Sort").tag(Mode.sort)
                Text("Choose").tag(Mode.choose)
            }
            .pickerStyle(.segmented)
            switch mode {
            case .sort:
                Text("Tap a photo that is in the wrong group to move it.")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                Button(allReviewed ? "All checked" : "The rest is right") { model.markAllReviewed() }
                    .disabled(allReviewed)
            case .choose:
                Text("Tap photos to put them in the test set. \(model.testSet.count) chosen.")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                HStack {
                    Button("Choose all likely") { model.chooseAllLikely() }
                    Spacer()
                    Button("Clear") { model.clearTestSet() }.disabled(model.testSet.isEmpty)
                }
                Text("\"Choose all likely\" leaves out photos that may show a person, and extra copies of one picture.")
                    .font(.caption).foregroundStyle(Palette.ink3)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.paper)
        .overlay(alignment: .bottom) { Palette.hairline.frame(height: 0.5) }
    }

    private var allReviewed: Bool { model.photos.allSatisfy { $0.reviewed || $0.group == .unchecked } }

    @ViewBuilder private func group(_ title: LocalizedStringKey, _ group: TrialPhoto.Group) -> some View {
        let photos = model.photos.filter { $0.group == group }
        // An empty "Couldn't check" is good news and needs no heading.
        if !(photos.isEmpty && group == .unchecked) {
            Section {
                ForEach(photos) { photo in
                    Button { tap(photo) } label: { ReviewTile(photo: photo, isChoosing: mode == .choose) }
                        .buttonStyle(.plain)
                        .accessibilityHint(mode == .sort ? "Moves it to the other group" : "Adds it to the test set or takes it out")
                }
            } header: {
                HStack {
                    TrialHeader(title)
                    Spacer()
                    Text("\(photos.count)").font(.caption).monospacedDigit().foregroundStyle(Palette.ink3)
                }
                .padding(.top, 16)
            }
        }
    }

    private func tap(_ photo: TrialPhoto) {
        switch mode {
        case .sort: withAnimation(.snappy) { model.move(photo.id) }
        case .choose:
            if photo.inTestSet { model.setInTestSet(photo.id, false) }
            else if photo.people == .found { askAbout = photo }
            else { model.setInTestSet(photo.id, true) }
        }
    }
}

private struct ReviewTile: View {
    let photo: TrialPhoto
    let isChoosing: Bool

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { TrialPicture(id: photo.id, maxPixel: 300) }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                Text(photo.firstPass.group == .unchecked ? "–" : photo.firstPass.confidence.formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption2.weight(.semibold)).monospacedDigit()
                    .modifier(Badge())
            }
            .overlay(alignment: .topLeading) {
                HStack(spacing: 2) {
                    if photo.people == .found { Image(systemName: "person.fill").modifier(Badge()) }
                    if photo.people == .unchecked { Image(systemName: "person.fill.questionmark").modifier(Badge()) }
                    if photo.movedTo != nil { Image(systemName: "arrow.left.arrow.right").modifier(Badge()) }
                }
                .font(.caption2)
            }
            .overlay(alignment: .topTrailing) {
                if photo.inTestSet {
                    Image(systemName: "checkmark.circle.fill").font(.title3)
                        .foregroundStyle(.white, Palette.coral).padding(4)
                } else if isChoosing {
                    Image(systemName: "circle").font(.title3)
                        .foregroundStyle(.white).shadow(radius: 2).padding(4)
                }
            }
            .overlay { if photo.inTestSet { Rectangle().strokeBorder(Palette.coral, lineWidth: 3) } }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(photo.inTestSet ? [.isButton, .isSelected] : .isButton)
    }

    private var spoken: String {
        var parts = [photo.takenAt?.formatted(date: .abbreviated, time: .shortened) ?? "Photo"]
        switch photo.group {
        case .likely: parts.append("likely architecture")
        case .unlikely: parts.append("probably not architecture")
        case .unchecked: parts.append("couldn't check")
        }
        if photo.firstPass.group != .unchecked {
            parts.append("\(Int((photo.firstPass.confidence * 100).rounded())) percent sure of architecture")
        }
        if photo.people == .found { parts.append("may show a person") }
        if photo.people == .unchecked { parts.append("couldn't check for people") }
        if photo.movedTo != nil { parts.append("moved by you") }
        if photo.inTestSet { parts.append("in the test set") }
        return parts.joined(separator: ", ")
    }
}

/// White on dark glass, readable over any photo.
private struct Badge: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(.black.opacity(0.6))
    }
}
#endif
