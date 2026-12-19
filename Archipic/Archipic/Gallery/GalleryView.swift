import SwiftUI
import SwiftData
import MapKit
import PhotosUI
import ImageIO

/// A gallery selection handed to the board composer. Identifiable so it can drive
/// `.sheet(item:)`, which builds the composer fresh with these photos.
struct BoardSelection: Identifiable {
    let id = UUID()
    let photos: [Photo]
}

enum GalleryLens: String, CaseIterable, Identifiable {
    case time = "Time", reference = "Reference", project = "Project", map = "Map"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .time: return "clock"
        case .reference: return "square.grid.2x2"
        case .project: return "folder"
        case .map: return "map"
        }
    }
}

/// Presents the Board composer full-screen (iPad) or as a sheet (iPhone). Full
/// screen gives the composer a regular width so its two-pane layout appears — a
/// page sheet stays compact and would hide it.
private struct ComposerPresenter: ViewModifier {
    @Binding var selection: BoardSelection?
    let fullScreen: Bool
    func body(content: Content) -> some View {
        if fullScreen {
            content.fullScreenCover(item: $selection) { sel in BoardComposerView(photos: sel.photos) }
        } else {
            content.sheet(item: $selection) { sel in BoardComposerView(photos: sel.photos) }
        }
    }
}

struct GalleryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var hSize
    @Query(sort: \Photo.createdAt, order: .reverse) private var photos: [Photo]

    /// The active lens. Owned by the host (ContentView) so an iPad sidebar can
    /// drive it; on iPhone the host still owns it and the in-view picker sets it.
    @Binding var lens: GalleryLens
    /// The in-view lens picker is shown on iPhone (compact); on iPad the split
    /// view's sidebar provides it instead, so it's hidden here.
    var showsLensPicker: Bool = true
    @State private var search = ""

    // Filters
    @State private var showFilter = false
    @State private var filterType: String?     // nil | "untagged" | building | element | graphic
    @State private var filterTypology: String? // e.g. "Civic" (building typology)
    @State private var filterMaterial: String? // e.g. "Brick"
    @State private var filterYear = 0          // 0 = any (capture year)
    @State private var filterProject: String?
    @State private var renamingProject: String?   // raises the shared rename prompt
    @State private var deletingProject: String?   // raises the shared delete confirmation
    @State private var filterFavorites = false
    @State private var filterMinRating = 0     // 0 = any

    // Selection
    @State private var selecting = false
    @State private var selected: Set<String> = []
    @State private var confirmDelete = false
    @State private var shareItems: [Any] = []   // JPEG file URLs (with metadata)
    @State private var showShare = false
    @AppStorage("stripGPSOnExport") private var stripGPSOnExport = false
    @State private var composerSelection: BoardSelection?   // selection to compose into a board
    @State private var showBoards = false             // saved-boards shelf
    // drag-to-paint selection
    @State private var gridWidth: CGFloat = 0
    @State private var dragMode: Bool? = nil          // true = selecting, false = deselecting
    @State private var dragPainted: Set<String> = []
    @State private var dragAxis: Bool? = nil          // true = horizontal (paint), false = vertical (scroll)

    // Import

    // Settings
    @State private var showSettings = false

    // Tag from existing Photos library
    @State private var showLibrary = false

    // Single-photo context-menu actions
    @State private var editTarget: Photo?
    @State private var photoToDelete: Photo?
    /// Shared tag clipboard (same key as the detail view) for copy/paste tags.
    @AppStorage(TagClipboard.key) private var copiedTagsJSON = ""

    private let cols = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    // Time-grid zoom: pinch to change how many photos per row (1...8). Persisted
    // so the last-used density is restored on the next launch (default 4).
    @AppStorage("gridCols") private var gridCols = 4
    @State private var pinchBaseCols: Int?

    // MARK: Derived

    private var filtersActive: Bool {
        filterType != nil || filterTypology != nil || filterMaterial != nil || filterYear > 0
            || filterProject != nil || filterFavorites || filterMinRating > 0
    }

    /// Whether the result bar (active-filter pills + count) is on screen.
    private var showResultBar: Bool { filtersActive || !search.isEmpty }

    /// A cheap value that changes whenever the visible result set could change.
    /// Animations key off this instead of `filtered` (an array of model objects
    /// that isn't usefully Equatable), so applying or clearing a filter reflows
    /// the grid smoothly rather than snapping to the new set.
    private var filterToken: String {
        "\(filterType ?? "")|\(filterTypology ?? "")|\(filterMaterial ?? "")|\(filterYear)"
            + "|\(filterProject ?? "")|\(filterFavorites)|\(filterMinRating)|\(search)"
    }

    private var filtered: [Photo] {
        let words = search.lowercased().split(separator: " ").map(String.init)
        let cal = Calendar.current
        return photos.filter { p in
            if filterFavorites && !p.isFavorite { return false }
            if filterMinRating > 0 && (p.humanTags.rating ?? 0) < filterMinRating { return false }
            if !words.isEmpty {
                let txt = p.searchText
                if !words.allSatisfy({ txt.contains($0) }) { return false }
            }
            if let ft = filterType {
                if ft == "untagged" { if !p.isUntagged { return false } }
                else if p.humanTags.type != ft { return false }
            }
            if let ty = filterTypology, p.humanTags.typology != ty { return false }
            if let mat = filterMaterial, !p.humanTags.materials.contains(mat) { return false }
            if filterYear > 0, cal.component(.year, from: p.createdAt) != filterYear { return false }
            if let fp = filterProject, p.project != fp { return false }
            return true
        }
    }

    private var projectNames: [String] {
        var seen = Set<String>(); var out: [String] = []
        for p in photos { if let n = p.project, !n.isEmpty, seen.insert(n).inserted { out.append(n) } }
        return Set(out).union(Settings.customProjects).sorted()
    }

    /// Distinct typologies / materials / capture-years present in the archive, so
    /// the filter only offers values that actually match something.
    private var typologyNames: [String] {
        var s = Set<String>()
        for p in photos { if let t = p.humanTags.typology, !t.isEmpty { s.insert(t) } }
        return s.sorted()
    }
    private var materialNames: [String] {
        var s = Set<String>()
        for p in photos { for m in p.humanTags.materials where !m.isEmpty { s.insert(m) } }
        return s.sorted()
    }
    private var years: [Int] {
        let cal = Calendar.current
        return Set(photos.map { cal.component(.year, from: $0.createdAt) }).sorted(by: >)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsLensPicker { lensPicker }
            if photos.isEmpty {
                emptyState
            } else {
                if showResultBar {
                    // Slide+fade in rather than popping, so the grid below eases
                    // down instead of jumping a row's height.
                    resultBar.transition(.move(edge: .top).combined(with: .opacity))
                }
                // Each lens shows its placeholder tiles immediately, then the
                // thumbnails fade in individually (see PhotoThumbnail) — the native
                // Photos feel, instead of a whole-grid crossfade or blink. `.id`
                // rebuilds on switch so every thumbnail runs its fade-in.
                Group {
                    switch lens {
                    case .time:      grid(filtered)
                    // Reference is a browse-only row index; in Select mode show a
                    // flat selectable grid instead (the row browser has no selection).
                    case .reference: if selecting { grid(filtered) } else { referenceLens }
                    case .project:   projectLens
                    case .map:       MapLens(photos: filtered.filter { $0.latitude != nil }, selecting: false)
                    }
                }
                .id(lens)
            }
        }
        // Coordinates the result bar sliding in/out with the grid easing to its
        // new position, so applying the first filter (or clearing the last) is
        // one motion instead of a layout jump.
        .animation(.easeInOut(duration: 0.24), value: showResultBar)
        .background(Palette.paper.ignoresSafeArea())
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
        .toolbar { galleryToolbar }
        .safeAreaInset(edge: .bottom) { if selecting { selectionBar } }
        .sheet(isPresented: $showFilter) {
            FilterSheet(type: $filterType, typology: $filterTypology, material: $filterMaterial,
                        year: $filterYear, project: $filterProject,
                        favorites: $filterFavorites, minRating: $filterMinRating,
                        projects: projectNames, typologies: typologyNames,
                        materials: materialNames, years: years)
        }
        .confirmationDialog("Delete \(selected.count) photo\(selected.count == 1 ? "" : "s")?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteSelected() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This can't be undone.") }
        .sheet(isPresented: $showShare) { ActivityView(items: shareItems) }
        // iPad presents the composer full-screen so its two-pane layout has room
        // (a page sheet reports a compact width and would stay single-column);
        // iPhone keeps the sheet.
        .modifier(ComposerPresenter(selection: $composerSelection, fullScreen: hSize == .regular))
        .sheet(isPresented: $showBoards) { BoardsListView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(item: $editTarget) { photo in
            TagSheetView(photo: photo) { editTarget = nil }
        }
        .fullScreenCover(isPresented: $showLibrary) { LibraryView() }
        .alert("Delete this photo?", isPresented: Binding(
            get: { photoToDelete != nil }, set: { if !$0 { photoToDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let p = photoToDelete { modelContext.delete(p); try? modelContext.save() }
                photoToDelete = nil
            }
            Button("Cancel", role: .cancel) { photoToDelete = nil }
        } message: { Text("This permanently removes the photo from your archive.") }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var galleryToolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { selecting = false; selected.removeAll() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(allSelected ? "Deselect All" : "Select All") { toggleSelectAll() }
            }
        } else {
            // Tag existing library photos — a dedicated button beside the camera
            // (both leading), since it's a primary way to add to the archive.
            ToolbarItem(placement: .topBarLeading) {
                Button { showLibrary = true } label: {
                    Image(systemName: "photo.on.rectangle.angled")
                }
                .accessibilityLabel("Tag from Photos")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showFilter = true } label: { Label("Filter", systemImage: "line.3.horizontal.decrease.circle") }
                    Button { selecting = true } label: { Label("Select", systemImage: "checkmark.circle") }
                    Button { showBoards = true } label: { Label("Boards", systemImage: "doc.richtext") }
                    Divider()
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }

    /// Photos actually shown in the current lens. Select-All must use this, not
    /// `filtered`, so it never selects (and then deletes) photos the lens hides —
    /// Map shows only located photos, Project only filed ones.
    private var visiblePhotos: [Photo] {
        switch lens {
        case .map:     return filtered.filter { $0.latitude != nil }
        case .project: return filtered.filter { !($0.project ?? "").isEmpty }
        default:       return filtered
        }
    }
    private var allSelected: Bool {
        !visiblePhotos.isEmpty && visiblePhotos.allSatisfy { selected.contains($0.id) }
    }
    private func toggleSelectAll() {
        let vis = visiblePhotos.map(\.id)
        if allSelected { vis.forEach { selected.remove($0) } } else { selected.formUnion(vis) }
    }

    // MARK: Lenses

    private var referenceLens: some View {
        ReferenceLens(photos: filtered, gridCols: $gridCols)
    }

    private var projectLens: some View {
        // Only photos that belong to a project (skip unfiled).
        let filed = filtered.filter { ($0.project ?? "").isEmpty == false }
        let groups = Dictionary(grouping: filed) { $0.project ?? "" }
        let keys = groups.keys.sorted()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                ForEach(keys, id: \.self) { key in
                    Section {
                        LazyVGrid(columns: cols, spacing: 2) {
                            ForEach(groups[key] ?? []) { cell($0) }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Text(key).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                            // Rename or delete the project right where it's shown.
                            Menu {
                                Button { renamingProject = key } label: { Label("Rename", systemImage: "pencil") }
                                Button(role: .destructive) { deletingProject = key } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Palette.ink2)
                                    .frame(width: 36, height: 28)
                                    .contentShape(Rectangle())
                            }
                        }
                        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
                        .background(Palette.paper)
                    }
                }
            }
        }
        .projectAdminDialogs(renaming: $renamingProject, deleting: $deletingProject, photos: photos) { old, new in
            // A filter still pointing at the old name would show an empty grid.
            if filterProject == old { filterProject = new }
        }
    }

    private func grid(_ items: [Photo]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: gridCols)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items) { cell($0) }
            }
            .animation(.easeInOut(duration: 0.2), value: gridCols)
            // Reflow when the filter changes: cells that survive the new filter
            // glide to their new slot (keeping their loaded thumbnail), and the
            // rest fade out — instead of the whole grid snapping.
            .animation(.easeInOut(duration: 0.26), value: filterToken)
            .background(GeometryReader { p in Color.clear
                .onAppear { gridWidth = p.size.width }
                .onChange(of: p.size.width) { _, w in gridWidth = w } })
            .coordinateSpace(name: "galgrid")
            // Drag horizontally across thumbnails to paint a selection; vertical
            // drags still scroll. The UIKit pan recognizer is told to coexist with
            // the scroll view's own pan, so scrolling keeps working. Select mode only.
            .paintSelectable(active: selecting,
                onChange: { loc, t in paintAt(loc, translation: t, items: items) },
                onEnd: endPaint)
        }
        // Pinch to change photos-per-row: spread = bigger/fewer, pinch = smaller/more.
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchBaseCols == nil { pinchBaseCols = gridCols }
                    let base = pinchBaseCols ?? gridCols
                    let steps = Int((value.magnification - 1) * 5)
                    gridCols = min(8, max(1, base - steps))
                }
                .onEnded { _ in pinchBaseCols = nil }
        )
    }

    /// Paint one drag sample: decide the axis once (across = select, down = scroll),
    /// then for a horizontal drag mark the thumbnail under the finger.
    private func paintAt(_ location: CGPoint, translation: CGSize, items: [Photo]) {
        if dragAxis == nil {
            guard abs(translation.width) > 6 || abs(translation.height) > 6 else { return }
            dragAxis = abs(translation.width) >= abs(translation.height)
        }
        guard dragAxis == true, gridWidth > 0, gridCols > 0 else { return }
        let cw = (gridWidth - CGFloat(gridCols - 1) * 2) / CGFloat(gridCols)
        let step = cw + 2
        let col = Int(location.x / step), row = Int(location.y / step)
        guard col >= 0, col < gridCols, row >= 0 else { return }
        let idx = row * gridCols + col
        guard idx >= 0, idx < items.count else { return }
        let id = items[idx].id
        if dragMode == nil { dragMode = !selected.contains(id) }
        if !dragPainted.contains(id) {
            dragPainted.insert(id)
            if dragMode == true { selected.insert(id) } else { selected.remove(id) }
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    private func endPaint() { dragAxis = nil; dragMode = nil; dragPainted.removeAll() }

    // MARK: Cell + badges

    @ViewBuilder
    private func cell(_ photo: Photo) -> some View {
        if selecting {
            Button { toggleSelect(photo) } label: {
                tile(photo, selected: selected.contains(photo.id))
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: photo.id) { tile(photo, selected: false) }
                .buttonStyle(.plain)
                .contextMenu { photoMenu(photo) }
        }
    }

    /// Native-style long-press menu for a single photo.
    @ViewBuilder
    private func photoMenu(_ photo: Photo) -> some View {
        Button { toggleFavorite(photo) } label: {
            Label(photo.isFavorite ? "Remove Favourite" : "Favourite",
                  systemImage: photo.isFavorite ? "heart.slash" : "heart")
        }
        Button { editTarget = photo } label: { Label("Edit tags", systemImage: "tag") }
        Divider()
        Button { copyTags(photo) } label: { Label("Copy tags", systemImage: "doc.on.doc") }
            .disabled(photo.humanTags.isEmpty)
        if let copied = TagClipboard.decode(copiedTagsJSON) {
            let s = TagSuggester.summary(copied)
            Button { pasteTags(photo) } label: {
                Label(s.isEmpty ? "Paste tags" : "Paste tags · \(s)", systemImage: "doc.on.clipboard")
            }
        }
        Divider()
        Button { shareOne(photo) } label: { Label("Share", systemImage: "square.and.arrow.up") }
        Divider()
        Button(role: .destructive) { photoToDelete = photo } label: { Label("Delete", systemImage: "trash") }
    }

    private func copyTags(_ photo: Photo) {
        copiedTagsJSON = TagClipboard.encode(photo.humanTags)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    private func pasteTags(_ photo: Photo) {
        guard let tags = TagClipboard.decode(copiedTagsJSON) else { return }
        photo.humanTags = photo.humanTags.mergingTaxonomy(from: tags)
        try? modelContext.save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func tile(_ photo: Photo, selected sel: Bool) -> some View {
        PhotoThumbnail(photo: photo)
            .aspectRatio(1, contentMode: .fill)
            .clipped()
            .overlay { if photo.isFavorite {
                Rectangle().strokeBorder(Color.red, lineWidth: 2)
            } }
            .overlay(alignment: .topLeading) { TileBadges(photo: photo).padding(4) }
            .overlay { if selecting {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(sel ? 0.35 : 0)
                    Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(sel ? Palette.coral : .white)
                        .font(.system(size: 20)).padding(5)
                        .shadow(radius: 1)
                }
            } }
    }

    private func toggleFavorite(_ photo: Photo) {
        photo.isFavorite.toggle()
        try? modelContext.save()
    }

    private func shareOne(_ photo: Photo) {
        // Export a JPEG file with the tags embedded as metadata (references and
        // edits included via PhotoImage.full).
        Task {
            if let url = await PhotoExport.jpegURL(for: photo, includeGPS: !stripGPSOnExport) {
                shareItems = [url]; showShare = true
            }
        }
    }

    private func toggleSelect(_ p: Photo) {
        if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) }
    }

    // MARK: Result bar / pills

    private var resultBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if filterFavorites { filterPill(label: "♥ Favourites") { filterFavorites = false } }
                    if filterMinRating > 0 { filterPill(label: "★ \(filterMinRating)+") { filterMinRating = 0 } }
                    if let ft = filterType { filterPill(label: ft.capitalized) { filterType = nil } }
                    if let ty = filterTypology { filterPill(label: ty) { filterTypology = nil } }
                    if let mt = filterMaterial { filterPill(label: mt) { filterMaterial = nil } }
                    if filterYear > 0 { filterPill(label: String(filterYear)) { filterYear = 0 } }
                    if let fp = filterProject { filterPill(label: fp) { filterProject = nil } }
                }
                // Clearing one pill lets the others slide over, rather than snap.
                .animation(.easeInOut(duration: 0.22), value: filterToken)
            }
            Text("\(filtered.count) of \(photos.count)")
                .font(.caption).foregroundStyle(Palette.ink3)
                .fixedSize()
                .contentTransition(.numericText())   // count rolls instead of snapping
                .animation(.easeInOut(duration: 0.22), value: filterToken)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func filterPill(label: String, clear: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.caption.weight(.medium))
            Button(action: clear) { Image(systemName: "xmark.circle.fill") }.foregroundStyle(Palette.ink3)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(Palette.tile))
        .foregroundStyle(Palette.ink)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

    // MARK: Selection action bar

    private var selectionBar: some View {
        HStack {
            Button { shareSelected() } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .disabled(selected.isEmpty)
            Spacer()
            Button { composeBoard() } label: { Label("Board", systemImage: "doc.richtext") }
                .disabled(selected.isEmpty)
            Spacer()
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                .disabled(selected.isEmpty)
        }
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(.bar)
    }

    /// Open the board composer pre-loaded with the current selection (in gallery
    /// order). The composer handles reorder / size / title / save / export.
    /// Presented via `.sheet(item:)` so the composer is built fresh with these
    /// photos — a `.sheet(isPresented:)` seeded the composer's order state before
    /// the selection was set, so it opened empty.
    private func composeBoard() {
        // Filter against all photos (not just the visible/filtered set) so a
        // selection made before tightening a filter isn't silently dropped —
        // matching Share and Delete. `photos` keeps the same gallery order.
        let picks = photos.filter { selected.contains($0.id) }
        guard !picks.isEmpty else { return }
        composerSelection = BoardSelection(photos: picks)
    }

    private func deleteSelected() {
        for p in photos where selected.contains(p.id) { modelContext.delete(p) }
        try? modelContext.save()
        selected.removeAll(); selecting = false
    }

    private func shareSelected() {
        // Export each selection to a JPEG file (with metadata), sequentially, so
        // only one bitmap is ever in memory — unlike holding N decoded UIImages.
        let targets = Array(photos.filter { selected.contains($0.id) }.prefix(40))
        guard !targets.isEmpty else { return }
        Task {
            var urls: [URL] = []
            for p in targets {
                if let url = await PhotoExport.jpegURL(for: p, includeGPS: !stripGPSOnExport) { urls.append(url) }
            }
            guard !urls.isEmpty else { return }
            shareItems = urls; showShare = true
        }
    }

    // MARK: Chrome

    private var lensPicker: some View {
        // App-unified pill toggle (same lemon language as tagging), not a native
        // segmented control. Stays enabled during Select so you can move between
        // lenses while picking.
        PillToggle(selection: $lens,
                   options: GalleryLens.allCases.map { PillOption(value: $0, label: $0.rawValue) })
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("Archipic")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Palette.ink)
            Text("No photos yet").foregroundStyle(Palette.ink3)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Tile badges

/// Untagged red dot (top-left), project lemon pill, reference mint pill.
struct TileBadges: View {
    let photo: Photo
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if photo.isUntagged {
                Circle().fill(Palette.coral).frame(width: 9, height: 9)
                    .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1))
            }
            if let proj = photo.project, !proj.isEmpty {
                pill(proj, Palette.lemon)
            } else if let ref = referenceLabel {
                pill(ref, Palette.mint)
            }
        }
    }
    private var referenceLabel: String? {
        let t = photo.humanTags
        switch t.type {
        case "building": return t.typology
        case "element": return t.element
        case "graphic": return t.graphicKind?.capitalized
        default: return nil
        }
    }
    private func pill(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 9, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(color))
            .foregroundStyle(.black)
    }
}

// MARK: - Filter sheet

private struct FilterSheet: View {
    @Binding var type: String?
    @Binding var typology: String?
    @Binding var material: String?
    @Binding var year: Int
    @Binding var project: String?
    @Binding var favorites: Bool
    @Binding var minRating: Int
    let projects: [String]
    let typologies: [String]
    let materials: [String]
    let years: [Int]
    @Environment(\.dismiss) private var dismiss

    private let types: [(String, String)] = [("untagged", "Untagged"), ("building", "Building"),
                                              ("element", "Element"), ("graphic", "Graphic")]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $favorites) {
                        Label("Favourites only", systemImage: "heart.fill")
                    }
                    .tint(Palette.coral)
                    Picker("Minimum rating", selection: $minRating) {
                        Text("Any").tag(0)
                        ForEach(1...5, id: \.self) { n in
                            Text(String(repeating: "★", count: n)).tag(n)
                        }
                    }
                }
                Section("Type") {
                    Picker("Type", selection: Binding(get: { type ?? "all" },
                                                      set: { type = $0 == "all" ? nil : $0 })) {
                        Text("All").tag("all")
                        ForEach(types, id: \.0) { Text($0.1).tag($0.0) }
                    }.pickerStyle(.inline).labelsHidden()
                }
                if !typologies.isEmpty || !materials.isEmpty || !years.isEmpty {
                    Section("Details") {
                        if !typologies.isEmpty {
                            Picker("Typology", selection: Binding(get: { typology ?? "" },
                                                                  set: { typology = $0.isEmpty ? nil : $0 })) {
                                Text("Any").tag("")
                                ForEach(typologies, id: \.self) { Text($0).tag($0) }
                            }.pickerStyle(.menu)
                        }
                        if !materials.isEmpty {
                            Picker("Material", selection: Binding(get: { material ?? "" },
                                                                  set: { material = $0.isEmpty ? nil : $0 })) {
                                Text("Any").tag("")
                                ForEach(materials, id: \.self) { Text($0).tag($0) }
                            }.pickerStyle(.menu)
                        }
                        if !years.isEmpty {
                            Picker("Year", selection: $year) {
                                Text("Any").tag(0)
                                ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                            }.pickerStyle(.menu)
                        }
                    }
                }
                if !projects.isEmpty {
                    Section("Project") {
                        Picker("Project", selection: Binding(get: { project ?? "" },
                                                             set: { project = $0.isEmpty ? nil : $0 })) {
                            Text("Any").tag("")
                            ForEach(projects, id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.inline).labelsHidden()
                    }
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        type = nil; typology = nil; material = nil; year = 0
                        project = nil; favorites = false; minRating = 0
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .tint(Palette.coral)
    }
}

// MARK: - Share sheet

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Drag-to-paint selection (UIKit pan that coexists with scrolling)

/// A UIKit pan recognizer bridged into SwiftUI. Its delegate allows simultaneous
/// recognition with the scroll view's own pan, so a horizontal paint-drag and a
/// vertical scroll can both work — something a plain SwiftUI DragGesture can't do
/// inside a ScrollView (it steals the touch and kills scrolling).
@available(iOS 18.0, *)
struct PaintPanGesture: UIGestureRecognizerRepresentable {
    var onChange: (CGPoint, CGSize) -> Void
    var onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.cancelsTouchesInView = false
        return g
    }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed:
            // Location in the grid's scrolling coordinate space, so the row index is
            // correct regardless of how far the grid has been scrolled.
            let loc = context.converter.location(in: .named("galgrid"))
            let t = g.translation(in: g.view)
            onChange(loc, CGSize(width: t.x, height: t.y))
        case .ended, .cancelled, .failed:
            onEnd()
        default: break
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

extension View {
    /// Attach the paint-select pan when `active` (iOS 18+); otherwise unchanged.
    @ViewBuilder
    func paintSelectable(active: Bool,
                         onChange: @escaping (CGPoint, CGSize) -> Void,
                         onEnd: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *), active {
            self.gesture(PaintPanGesture(onChange: onChange, onEnd: onEnd))
        } else {
            self
        }
    }
}

// MARK: - Thumbnail

/// Thumbnail that decodes a downsampled image off the main thread.
struct PhotoThumbnail: View {
    let photo: Photo
    @State private var image: UIImage?
    /// Bumped to load again when a Photos lookup lands (see the onChange below).
    @State private var retry = 0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Palette.tile
                if let image {
                    // Fade from the placeholder tile to the photo as it decodes,
                    // like the native Photos grid (see the withAnimation below).
                    Image(uiImage: image).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .bottomTrailing) {
                if photo.isVideo {
                    let d = max(9, min(geo.size.width, geo.size.height) * 0.2)
                    Image(systemName: "play.fill")
                        .font(.system(size: d * 0.62, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: d, height: d)
                        .background(.black.opacity(0.4), in: Circle())
                        .shadow(color: .black.opacity(0.3), radius: 1)
                        .padding(d * 0.34)
                        .allowsHitTesting(false)
                }
            }
            .task(id: "\(photo.id)#\(photo.hasEdits)#\(retry)") {
                // Reset first: this cell is reused for different photos (grid and
                // board-miniature recycling), so keeping a present image would show
                // the previous photo's bitmap. Keying on id+hasEdits also reruns
                // this when an edit is applied elsewhere, so the thumbnail refreshes.
                image = nil
                let base: UIImage?
                // Videos carry their (framing-cropped) poster in imageData.
                if photo.isVideo, !photo.imageData.isEmpty {
                    base = await Self.thumbnail(from: photo.imageData, maxPixel: 400)
                } else if photo.isReference {
                    base = await PhotosLibrary.image(for: photo, maxPixel: 400)
                } else {
                    base = await Self.thumbnail(from: photo.imageData, maxPixel: 400)
                }
                // The photo may have been deleted during the load (e.g. a no-confirm
                // delete in the Reference lens while an iCloud thumbnail resolves);
                // reading a deleted SwiftData model traps, so bail if it's gone.
                if let base, photo.modelContext != nil {
                    let out = (photo.hasEdits && !photo.isVideo) ? PhotoEdits.render(base, photo) : base
                    withAnimation(.easeOut(duration: 0.3)) { image = out }
                }
            }
            // A shot from another device stays blank until this device has looked
            // it up by its cloud identifier. When a lookup lands, try a blank
            // Photos picture again. Cells that already show a picture don't reload.
            .onChange(of: ReferenceResolver.shared.generation) {
                guard image == nil, photo.modelContext != nil, photo.isReference else { return }
                retry += 1
            }
        }
    }

    static func thumbnail(from data: Data, maxPixel: CGFloat) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }.value
    }
}

// MARK: - Map lens

private struct MapLens: View {
    let photos: [Photo]
    var selecting: Bool

    var body: some View {
        if photos.isEmpty {
            ContentUnavailableView("No located photos", systemImage: "mappin.slash",
                                   description: Text("Photos you take with location on will appear here."))
        } else {
            Map {
                ForEach(photos) { photo in
                    if let lat = photo.latitude, let lon = photo.longitude {
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
                            NavigationLink(value: photo.id) {
                                PhotoThumbnail(photo: photo)
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white, lineWidth: 2))
                                    .shadow(radius: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
