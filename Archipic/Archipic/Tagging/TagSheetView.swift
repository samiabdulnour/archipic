import SwiftUI
import StoreKit
import SwiftData

/// Post-capture tagging. Binds to a freshly-saved Photo so the image is never
/// lost — Save commits the chosen tags, Skip leaves it untagged (only `type`
/// kept). The editable form itself lives in `TagForm`.
struct TagSheetView: View {
    @Bindable var photo: Photo
    /// When set, Save applies the chosen tags to *every* photo here (batch
    /// tagging from the library); `photo` is just the one shown in the card.
    var batchPhotos: [Photo]? = nil
    /// Sequential ("one by one") tagging: the previous photo's tags/project for
    /// one-tap reuse, the N-of-M progress, and an exit hook.
    var previousTags: HumanTags? = nil
    var previousProject: String? = nil
    var progress: (current: Int, total: Int)? = nil
    var onExit: (() -> Void)? = nil
    /// Set by the camera for the shot just taken: shows a Delete button, and is
    /// called once the picture is gone from Photos. The camera then closes this
    /// sheet and removes the record.
    var onDeleted: (() -> Void)? = nil
    /// The shot's Photos-library write, if it is still running.
    var pendingSave: (String) -> Task<String?, Never>? = { _ in nil }
    var onDone: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    @State private var tags = HumanTags()
    @State private var project = ""
    @State private var showFullscreen = false
    @State private var headerImage: UIImage?
    @State private var labelImage: UIImage?
    @AppStorage("autoSuggestTags") private var autoSuggestTags = true
    @State private var suggestion: HumanTags?
    @State private var deleteTarget: Photo?

    var body: some View {
        VStack(spacing: 0) {
            if let progress { sequentialBar(progress) }
            header
            Divider().overlay(Palette.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let s = suggestion, tags.type == nil { suggestionBanner(s) }
                    if let prev = previousTags, prev.type != nil { usePreviousButton(prev) }
                    TagForm(tags: $tags, project: $project, labelImage: $labelImage,
                            isLibraryPhoto: photo.isReference && !photo.isCameraShot)
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 28)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear {
            tags = photo.humanTags; project = photo.project ?? ""
            if let d = photo.labelImageData { labelImage = UIImage(data: d) }
        }
        .task(id: photo.id) {
            let img = await PhotoImage.full(for: photo)
            headerImage = img
            // On-device suggestion for an untagged photo (opt-in). Stored separately
            // in machineTagsData; surfaced as a banner the owner confirms.
            if autoSuggestTags, tags.type == nil, let img, let s = await TagSuggester.suggest(for: img),
               // The shot can be deleted from this sheet while the suggestion is
               // worked out; writing to a deleted record crashes.
               !Task.isCancelled, photo.modelContext != nil {
                suggestion = s
                photo.machineTagsData = (try? JSONEncoder().encode(s)) ?? Data()
            }
        }
        .interactiveDismissDisabled(false)
        .modifier(DeleteShot(target: $deleteTarget, pendingSave: pendingSave,
                             onDeleted: { _ in onDeleted?() }))
        .fullScreenCover(isPresented: $showFullscreen) {
            IntrospectionView(image: headerImage) { showFullscreen = false }
        }
    }

    /// On-device tag suggestion — a tappable banner above the form. Lemon, to match
    /// the tagging accent; the raw guess already lives in `machineTagsData`.
    private func suggestionBanner(_ s: HumanTags) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Palette.lemon)
            VStack(alignment: .leading, spacing: 1) {
                Text("Suggested").font(.caption2.weight(.semibold)).foregroundStyle(Palette.ink3)
                Text(TagSuggester.summary(s)).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                if let detail = ocrDetail(s) {
                    Text(detail).font(.caption2).foregroundStyle(Palette.ink3).lineLimit(1)
                }
            }
            Spacer()
            Button("Apply") { applySuggestion(s) }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color(white: 0.13))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Palette.lemon))
                .buttonStyle(.plain)
            Button { withAnimation { suggestion = nil } } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Palette.ink3)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.lemon.opacity(0.14)))
    }

    private func applySuggestion(_ s: HumanTags) {
        tags.type = s.type
        if tags.typology == nil { tags.typology = s.typology }
        if tags.elementCategory == nil { tags.elementCategory = s.elementCategory }
        if tags.graphicKind == nil { tags.graphicKind = s.graphicKind }
        // OCR'd graphic details — only fill empties, never overwrite what's typed.
        if (tags.title ?? "").isEmpty { tags.title = s.title }
        if (tags.creator ?? "").isEmpty { tags.creator = s.creator }
        if (tags.year ?? "").isEmpty { tags.year = s.year }
        withAnimation { suggestion = nil }
    }

    /// The text OCR pulled from a graphic, for the banner's second line.
    private func ocrDetail(_ s: HumanTags) -> String? {
        let parts = [s.title.map { "“\($0)”" }, s.creator, s.year]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "One by one" session header: progress + an exit out of the whole run.
    private func sequentialBar(_ p: (current: Int, total: Int)) -> some View {
        HStack {
            Text("\(p.current) of \(p.total)")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink3)
            Spacer()
            Button("Done") { onExit?() }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.coral)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 2)
    }

    /// One-tap reuse of the previous photo's tags — fast path for a "cleaning" run.
    private func usePreviousButton(_ prev: HumanTags) -> some View {
        Button {
            tags = prev
            if let pp = previousProject { project = pp }
        } label: {
            Label("Use previous tags", systemImage: "arrow.uturn.backward")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.coral.opacity(0.14)))
                .foregroundStyle(Palette.coral)
        }
        .buttonStyle(.plain)
    }

    // MARK: Header — Skip · photo · Save

    /// A big full-width 1:1 photo with Skip / Save floating on its lower corners.
    private var header: some View {
        photoCard
            .overlay(alignment: .bottomLeading) {
                skipButton.padding(.leading, 24).padding(.bottom, 18)
            }
            .overlay(alignment: .bottomTrailing) {
                saveButton.padding(.trailing, 24).padding(.bottom, 18)
            }
            .overlay(alignment: .topLeading) {
                if onDeleted != nil { deleteButton.padding(.leading, 16).padding(.top, 10) }
            }
    }

    /// Skip — a frosted-glass pill that picks up the photo behind it.
    private var skipButton: some View {
        Button { finish() } label: {
            HStack(spacing: 7) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                Text("Skip").font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }

    /// Delete — for a wrong shot. Away from Skip and Save, so it isn't hit by habit.
    private var deleteButton: some View {
        Button { deleteTarget = photo } label: {
            Image(systemName: "trash")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(photo.isVideo ? "Delete video" : "Delete photo")
    }

    /// Save — the primary action: always a lemon pill with dark text. Tagging is
    /// optional; with no Kind chosen, Save simply keeps the photo untagged so the
    /// owner can tag it later from the gallery.
    private var saveButton: some View {
        Button { commit() } label: {
            HStack(spacing: 7) {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
                Text("Save").font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Color(white: 0.13))
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Capsule().fill(Palette.lemon))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }

    /// Tap the photo (anywhere but the buttons) to inspect it fullscreen.
    private var photoCard: some View {
        Button { showFullscreen = true } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    ZStack {
                        if let img = headerImage {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Palette.tile
                        }
                        LinearGradient(colors: [.clear, .black.opacity(0.45)],
                                       startPoint: .center, endPoint: .bottom)
                    }
                }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(Circle().fill(.black.opacity(0.4)))
                        .padding(10)
                }
                .overlay(alignment: .topLeading) {
                    if let n = batchPhotos?.count, n > 1 {
                        Text("Tagging \(n) photos")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(Palette.coral))
                            .padding(10)
                    }
                }
        }
        .buttonStyle(.plain)
    }


    // MARK: Persist

    private func commit() {
        let trimmed = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let proj = trimmed.isEmpty ? nil : trimmed
        for p in (batchPhotos ?? [photo]) {
            p.humanTags = tags
            p.project = proj
            // Hitting Save means "keep this photo" — even with no Kind chosen. For a
            // library reference, mark it kept so the untagged-skip cleanup spares it.
            if p.isReference && !p.isCameraShot && p.importedAt == nil { p.importedAt = Date() }
        }
        photo.labelImageData = labelImage?.jpegData(compressionQuality: 0.85)
        try? modelContext.save()
        // Saving a photo once the archive holds 20 is a genuine success moment —
        // a milestone in a growing archive. Only for a single save (not
        // mid-batch), gated to once per version by ReviewPrompt.
        if progress == nil, batchPhotos == nil,
           let total = try? modelContext.fetchCount(FetchDescriptor<Photo>()),
           total >= ReviewPrompt.photoMilestone {
            ReviewPrompt.ask(requestReview)
        }
        finish()
    }

    private func finish() {
        onDone()
        // In a sequential run, onDone advances to the next photo and the host
        // keeps the cover up; otherwise clear the presentation.
        if progress == nil { dismiss() }
    }
}

/// Drives a "one by one" tagging run over a queue of photos: shows each in turn,
/// advancing on Save/Skip, and offers the previous photo's tags for reuse.
struct SequentialTagView: View {
    let queue: [Photo]
    var onFinished: () -> Void
    @State private var index = 0
    @State private var previousTags: HumanTags?
    @State private var previousProject: String?

    var body: some View {
        Group {
            if index < queue.count {
                let photo = queue[index]
                TagSheetView(photo: photo,
                             previousTags: previousTags,
                             previousProject: previousProject,
                             progress: (index + 1, queue.count),
                             onExit: { index = queue.count },
                             onDone: {
                                if photo.humanTags.type != nil {
                                    previousTags = photo.humanTags
                                    previousProject = photo.project
                                }
                                index += 1
                             })
                    .id(photo.id)   // fresh tag state for each photo
            } else {
                Color.clear.onAppear { onFinished() }
            }
        }
    }
}

/// A single selectable tag button.
struct TagChip: View {
    let label: String
    let symbol: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 17))
                }
                Text(label)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: symbol == nil ? 44 : 60)
            .background(selected ? Palette.coral.opacity(0.16) : Palette.tile)
            .foregroundStyle(selected ? Palette.coral : Palette.ink)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Palette.coral : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}
