import SwiftUI
import SwiftData
import Photos
import CoreLocation

/// Settings → Photos library → "Re-link missing photos".
///
/// For records whose picture can't be found on this device and that have no
/// cloud identifier: usually shots from an iPhone that was wiped before it ever
/// ran the version that fills cloud identifiers in. The old pointer is gone for
/// good, but the photo itself is often still in iCloud Photos. This screen
/// looks for it by **when** and **where** it was taken:
///
/// - A photo tagged from the library stored the photo's own date and place, so
///   its match is exact.
/// - A camera shot stored the shutter time and GPS, which are within a second
///   or two of the copy Archipic saved into Photos.
///
/// Nothing is saved until the owner confirms. Only clear, one-to-one matches
/// are ticked in advance; when two photos fit (say, two shots a second apart)
/// the owner picks. Confirming saves the matched photo's cloud identifier on
/// the record (`assetCloudID`, which syncs), so every device finds it from
/// then on. The record's own `assetLocalID` is never touched.
struct RelinkView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var photos: [Photo]

    private enum Stage { case idle, searching, results, saving, done(linked: Int, failed: Int) }
    @State private var stage: Stage = .idle
    @State private var rows: [RelinkRowModel] = []
    @State private var unmatched = 0
    /// record id → the Photos local identifier the owner picked for it.
    @State private var chosen: [String: String] = [:]

    var body: some View {
        Form {
            Section {
                Text("For photos whose original iPhone or iPad is gone. Archipic looks in your Photos library for a photo taken at the same time and place, and shows you what it found. Nothing changes until you confirm.")
                Text("If you still have the device that took them, open Archipic there instead. That links them exactly.")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)

            switch stage {
            case .idle:
                Section { Button("Look for matches") { Task { await search() } } }
            case .searching:
                Section { HStack { ProgressView(); Text("Looking…").padding(.leading, 8) } }
            case .results, .saving:
                resultsSections
            case .done(let linked, let failed):
                Section {
                    Text("^[\(linked) photo](inflect: true) linked.")
                    if failed > 0 {
                        Text("^[\(failed) photo](inflect: true) couldn't be linked. Try again later.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("Re-link missing photos")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var resultsSections: some View {
        if rows.isEmpty {
            Section {
                Text("No matches found on this device.")
            } footer: {
                Text("Photos that are still downloading from iCloud Photos aren't listed here. They link themselves once they arrive.")
            }
        } else {
            Section {
                ForEach(rows) { row in
                    RelinkRow(row: row, chosen: chosen[row.id]) { localID in pick(localID, for: row.id) }
                }
            } footer: {
                Text("Tap a photo to choose it, or tap it again to leave that record as it is.")
            }
        }
        if unmatched > 0 {
            Section {
                Text("^[\(unmatched) photo](inflect: true) had no match on this device.")
                    .foregroundStyle(.secondary)
            }
        }
        if !rows.isEmpty {
            Section {
                Button {
                    Task { await save() }
                } label: {
                    if case .saving = stage { ProgressView() } else {
                        Text("Link ^[\(chosen.count) photo](inflect: true)")
                    }
                }
                .disabled(chosen.isEmpty || isSaving)
            }
        }
    }

    private var isSaving: Bool { if case .saving = stage { return true } else { return false } }

    /// Choose `localID` for a record (or clear it if it was already chosen).
    /// One Photos photo can only go to one record.
    private func pick(_ localID: String, for recordID: String) {
        if chosen[recordID] == localID { chosen[recordID] = nil; return }
        for (other, id) in chosen where id == localID { chosen[other] = nil }
        chosen[recordID] = localID
    }

    // MARK: Search

    private func search() async {
        stage = .searching
        let resolver = ReferenceResolver.shared
        // Photos already shown by some record on this device: never offered again.
        var taken = Set<String>()
        for p in photos { taken.formUnion(resolver.candidateLocalIDs(for: p)) }
        // Records that point at Photos but have no cloud identifier. Whether
        // their own pointer works here is checked in the background.
        let records: [RelinkSearch.Record] = photos.compactMap { p in
            guard p.assetCloudID == nil, let local = p.assetLocalID, !local.isEmpty else { return nil }
            return RelinkSearch.Record(id: p.id, localID: local, createdAt: p.createdAt,
                                       latitude: p.latitude, longitude: p.longitude, isVideo: p.isVideo)
        }
        let ignoreLocal = ReferenceResolver.ignoresLocalIDs
        let found = await Task.detached(priority: .userInitiated) {
            RelinkSearch.find(records, excluding: taken, ignoreLocal: ignoreLocal)
        }.value

        // A Photos photo that fits more than one record is never ticked in advance.
        var claims: [String: Int] = [:]
        for matches in found.matches.values { for m in matches { claims[m.localID, default: 0] += 1 } }

        let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var newRows: [RelinkRowModel] = []
        var preselected: [String: String] = [:]
        for record in records {
            guard let matches = found.matches[record.id], !matches.isEmpty,
                  let photo = byID[record.id], photo.modelContext != nil else { continue }
            let row = RelinkRowModel(id: record.id, createdAt: record.createdAt,
                                     summary: Self.summary(for: photo),
                                     poster: photo.isVideo && !photo.imageData.isEmpty ? photo.imageData : nil,
                                     matches: matches,
                                     shared: matches.contains { (claims[$0.localID] ?? 0) > 1 })
            if row.isClear, let only = matches.first { preselected[record.id] = only.localID }
            newRows.append(row)
        }
        rows = newRows.sorted { $0.createdAt > $1.createdAt }
        unmatched = found.unmatched
        chosen = preselected
        stage = .results
    }

    // MARK: Save

    private func save() async {
        stage = .saving
        let picks = chosen
        // Ask Photos for the cloud identifier of each chosen photo.
        let cloudIDs = await Task.detached(priority: .userInitiated) { () -> [String: String] in
            var out: [String: String] = [:]
            let mappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: Array(Set(picks.values)))
            for (local, result) in mappings {
                if case .success(let cloud) = result { out[local] = cloud.stringValue }
            }
            return out
        }.value

        var linked = 0, failed = 0
        for p in photos {
            guard let local = picks[p.id] else { continue }
            // The record may have been deleted meanwhile; touching a deleted
            // SwiftData record crashes, so check first.
            guard p.modelContext != nil else { failed += 1; continue }
            // Only fill an empty field: never replace a link another device made.
            guard p.assetCloudID == nil, let cloud = cloudIDs[local] else { failed += 1; continue }
            p.assetCloudID = cloud
            linked += 1
        }
        if linked > 0 { try? modelContext.save() }
        ReferenceResolver.shared.refresh(in: .zero)   // look the new links up now
        stage = .done(linked: linked, failed: failed)
    }

    /// A short line that helps recognise a record without its picture:
    /// project, kind, and its most specific tag.
    static func summary(for photo: Photo) -> String {
        let t = photo.humanTags
        let kind = TagVocab.types.first { $0.id == t.type }?.label
        let detail = t.title ?? t.element ?? t.typology ?? t.graphicKind?.capitalized
        var parts = [photo.project, kind, detail].compactMap { $0 }.filter { !$0.isEmpty }
        if photo.isVideo { parts.append("Video") }
        return parts.isEmpty ? "Untagged" : parts.joined(separator: " · ")
    }
}

// MARK: - One row

struct RelinkRowModel: Identifiable {
    let id: String
    let createdAt: Date
    let summary: String
    /// A video record keeps its poster frame, so it can be compared by eye.
    let poster: Data?
    let matches: [RelinkSearch.Match]
    /// True when one of these photos also fits another record.
    let shared: Bool

    /// One candidate, not wanted by any other record, at the same place (or,
    /// when neither side knows the place, within a second).
    var isClear: Bool {
        guard matches.count == 1, !shared, let m = matches.first else { return false }
        if let d = m.distance { return d <= 50 }
        return !m.eitherHasLocation && m.timeGap <= 1
    }

    var quality: LocalizedStringKey {
        if matches.count > 1 || shared { return "More than one photo fits. Tap the right one, or none." }
        guard let m = matches.first else { return "" }
        let secs = Int(m.timeGap.rounded())
        if let d = m.distance {
            if d <= 50 { return secs <= 2 ? "Same time and place." : "Same place, \(secs) s apart." }
            return "Taken \(Int(d.rounded())) m away, \(secs) s apart."
        }
        return secs <= 1 ? "Same time. No location to compare." : "\(secs) s apart. No location to compare."
    }
}

private struct RelinkRow: View {
    let row: RelinkRowModel
    let chosen: String?
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.createdAt.formatted(date: .abbreviated, time: .standard))
                .font(.subheadline.weight(.semibold))
            Text(row.summary).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let poster = row.poster, let img = UIImage(data: poster) {
                    // The record's own poster, for comparison.
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: 64, height: 64).clipped()
                        .overlay(alignment: .bottomLeading) {
                            Text("Archipic").font(.caption2).padding(2)
                                .background(.black.opacity(0.5)).foregroundStyle(.white)
                        }
                    Image(systemName: "arrow.left.and.right").foregroundStyle(.secondary)
                }
                ForEach(row.matches.prefix(4)) { m in
                    Button { onPick(m.localID) } label: {
                        AssetThumb(localID: m.localID)
                            .frame(width: 64, height: 64).clipped()
                            .overlay {
                                if chosen == m.localID {
                                    Rectangle().strokeBorder(Palette.coral, lineWidth: 3)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if chosen == m.localID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.white, Palette.coral).padding(3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(row.quality).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// A small picture of a Photos-library photo, by its identifier on this device.
private struct AssetThumb: View {
    let localID: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Palette.tile
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: localID) {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject
            else { return }
            image = await PhotosLibrary.image(asset: asset, maxPixel: 200)
        }
    }
}

// MARK: - The search

/// Finds Photos-library photos that fit a record by date and place. Runs off
/// the main thread, on plain values only.
enum RelinkSearch {
    struct Record: Sendable {
        let id: String
        let localID: String
        let createdAt: Date
        let latitude: Double?
        let longitude: Double?
        let isVideo: Bool
    }

    struct Match: Sendable, Identifiable, Hashable {
        let localID: String
        /// Seconds between the record's time and the photo's.
        let timeGap: TimeInterval
        /// Metres between the two places, when both have one.
        let distance: CLLocationDistance?
        /// True when the record or the photo has a place (so a missing
        /// distance means only one side knows it).
        let eitherHasLocation: Bool
        var id: String { localID }
    }

    struct Result: Sendable {
        /// record id → fitting photos, best first.
        var matches: [String: [Match]] = [:]
        /// Records looked for that found nothing.
        var unmatched = 0
    }

    /// How far apart the record's time and the photo's may be.
    static let window: TimeInterval = 10
    /// Two places further apart than this are different places.
    static let farAway: CLLocationDistance = 200

    static func find(_ records: [Record], excluding taken: Set<String>, ignoreLocal: Bool) -> Result {
        var out = Result()

        // Skip records whose own pointer still works here: they aren't missing.
        // (The debug switch pretends none work, so the tool can be tried on one device.)
        var working = Set<String>()
        if !ignoreLocal {
            let ids = records.map(\.localID)
            for start in stride(from: 0, to: ids.count, by: 500) {
                let chunk = Array(ids[start..<min(start + 500, ids.count)])
                PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: nil)
                    .enumerateObjects { a, _, _ in working.insert(a.localIdentifier) }
            }
        }

        for record in records where !working.contains(record.localID) {
            let t = record.createdAt
            // A video record is made when recording stops, while Photos may date
            // the movie from when it started, so look back further for videos
            // and compare against both ends of the clip.
            let from = record.isVideo ? t.addingTimeInterval(-30 * 60) : t.addingTimeInterval(-window)
            let opts = PHFetchOptions()
            opts.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@ AND mediaType == %d",
                                         from as NSDate, t.addingTimeInterval(window) as NSDate,
                                         (record.isVideo ? PHAssetMediaType.video : .image).rawValue)
            let place = record.latitude.flatMap { lat in
                record.longitude.map { CLLocation(latitude: lat, longitude: $0) }
            }

            var matches: [Match] = []
            PHAsset.fetchAssets(with: opts).enumerateObjects { asset, _, _ in
                guard !taken.contains(asset.localIdentifier), let start = asset.creationDate else { return }
                var gap = abs(start.timeIntervalSince(t))
                if record.isVideo { gap = min(gap, abs(start.addingTimeInterval(asset.duration).timeIntervalSince(t))) }
                guard gap <= window else { return }
                var distance: CLLocationDistance?
                if let place, let there = asset.location {
                    let d = place.distance(from: there)
                    if d > farAway { return }   // same time, different place
                    distance = d
                }
                matches.append(Match(localID: asset.localIdentifier, timeGap: gap, distance: distance,
                                     eitherHasLocation: place != nil || asset.location != nil))
            }
            if matches.isEmpty {
                out.unmatched += 1
            } else {
                out.matches[record.id] = matches.sorted {
                    ($0.timeGap, $0.distance ?? farAway) < ($1.timeGap, $1.distance ?? farAway)
                }
            }
        }
        return out
    }
}
