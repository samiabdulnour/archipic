#if DEBUG
import SwiftUI

/// Small pieces shared by the trial's screens.

/// A section title in the same style as the rest of Settings.
struct TrialHeader: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View {
        Text(title).font(.caption.weight(.semibold)).tracking(1.2)
            .foregroundStyle(Palette.coral).textCase(.uppercase)
    }
}

/// Shown wherever a made-up answer appears.
struct SampleBanner: View {
    var body: some View {
        Label("Sample, not real recognition", systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(hex: "16140F"))      // dark on lemon, in light and dark mode
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Palette.lemon, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// A photo from Apple Photos, by its identifier.
struct TrialPicture: View {
    let id: String
    let maxPixel: CGFloat
    var fills = true
    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            Palette.tile
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
            } else if isMissing {
                VStack(spacing: 4) {
                    Image(systemName: "photo.badge.exclamationmark")
                    if !fills { Text("This photo isn't available on this phone.").font(.footnote) }
                }
                .foregroundStyle(Palette.ink3)
            } else {
                ProgressView()
            }
        }
        .task(id: id) {
            image = nil
            isMissing = false
            var loaded: UIImage?
            if let asset = TrialScanner.asset(id) {
                loaded = await TrialScanner.picture(asset, maxPixel: maxPixel)
            }
            guard !Task.isCancelled else { return }
            image = loaded
            isMissing = loaded == nil
        }
    }
}

/// A row with a name and a number.
struct CountRow: View {
    let title: LocalizedStringKey
    let count: Int
    init(_ title: LocalizedStringKey, _ count: Int) { self.title = title; self.count = count }
    var body: some View {
        LabeledContent { Text("\(count)").monospacedDigit() } label: { Text(title) }
    }
}

/// A choice button that grows with the text size.
struct TrialChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)        // a little smaller beats a broken word
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Palette.coral.opacity(0.16) : Palette.tile)
                .foregroundStyle(selected ? Palette.coral : Palette.ink)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Palette.coral : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Lays chips out in as many columns as fit, fewer when the text is large.
struct ChipGrid<Content: View>: View {
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 92
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(width, 280)), spacing: 8)], spacing: 8) { content }
    }
}

extension View {
    /// The warm paper background every Settings screen has.
    func trialForm(_ title: LocalizedStringKey) -> some View {
        scrollContentBackground(.hidden)
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
