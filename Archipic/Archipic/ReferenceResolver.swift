import Foundation
import Photos
import PhotosUI
import SwiftData
import UIKit
import os

/// Keeps every record that points at the Photos library working on *this*
/// device.
///
/// In plain words: a record that points at Photos (a camera shot, a tagged
/// library photo, a video) stores Apple's *local identifier* in
/// `Photo.assetLocalID`. That name only works on the device that made it, so on
/// the iPad a shot from the iPhone shows its tags but no picture. Apple also
/// gives every photo a *cloud identifier* that names the same photo on every
/// device signed in to the same Apple Account.
///
/// Whenever the app comes to the front, or the Photos library changes, this
/// does two jobs in batches, in the background:
///
/// 1. **Backfill.** Records whose local identifier works here but that have no
///    cloud identifier yet: ask Photos for it and save it on the record
///    (`Photo.assetCloudID`). That field syncs, so the other devices learn it.
/// 2. **Resolve.** Records whose local identifier does *not* work here: turn
///    the cloud identifier into this device's own local identifier and remember
///    the answer in a small file on this device only (`ReferenceCache`).
///
/// It never writes `assetLocalID`. That field syncs, so if each device wrote
/// its own answer there, the devices would overwrite each other forever. It
/// never clears or deletes anything either.
///
/// It only runs once the owner has let Archipic read Photos on this device.
/// The lookups would otherwise trigger a permission prompt out of nowhere.
@MainActor
@Observable
final class ReferenceResolver {
    static let shared = ReferenceResolver()

    /// Goes up by one whenever a lookup lands that can change what a picture
    /// shows. Grid cells watch it and retry a picture that's still blank.
    private(set) var generation = 0

    /// What Settings → Photos library shows. nil until the first check has finished.
    private(set) var report: Report?

    /// Counts for Settings → Photos library.
    struct Report: Equatable {
        /// Photos access on this device, for the reason line and its button.
        var access: PHAuthorizationStatus
        /// Records that point at the Photos library.
        var total = 0
        /// Records whose picture can't be shown on this device right now.
        var unavailable = 0
        /// …of which: no cloud identifier yet, because the device that made
        /// them hasn't opened this version of Archipic since.
        var notLinkedYet = 0
        /// …of which: have a cloud identifier, but Photos here can't find the
        /// photo (still downloading from iCloud Photos, outside a limited
        /// selection, or no longer in the library).
        var notFound = 0
    }

    // Debug builds only: pretend this device's own local identifiers don't
    // work, so the cloud path can be tested on one device.
    nonisolated static let debugIgnoreLocalIDsKey = "debugIgnoreLocalIDs"
    nonisolated static var ignoresLocalIDs: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: debugIgnoreLocalIDsKey)
        #else
        false
        #endif
    }

    /// This device's answers. Watched by SwiftUI, so "Tag from library"
    /// redraws its check marks when new answers land.
    private var cache = ReferenceCache.load()
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var runAgain = false
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var scheduledFor: ContinuousClock.Instant?
    @ObservationIgnored private var watcher: LibraryWatcher?
    @ObservationIgnored private let log = Logger(subsystem: "com.samiabdulnour.archive", category: "PhotosLinks")

    private init() {}

    // MARK: Triggers

    /// Called once from `ContentView` with the app's main model context.
    func start(with context: ModelContext) {
        self.context = context
        refresh()
    }

    /// Check again soon. Several calls close together run the check once.
    func refresh(in delay: Duration = .seconds(1)) {
        let due = ContinuousClock.now + delay
        // A check is already booked at or before this time: that one will do.
        if let booked = scheduledFor, booked <= due { return }
        scheduled?.cancel()
        scheduledFor = due
        scheduled = Task { [weak self] in
            try? await Task.sleep(until: due, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.scheduledFor = nil
            await self.run()
        }
    }

    /// The Photos library changed (a new shot was saved, iCloud Photos brought
    /// photos down, the limited selection changed). These can arrive in a
    /// stream while iCloud downloads, so check at most every ten seconds.
    fileprivate func libraryChanged() {
        refresh(in: .seconds(10))
    }

    // MARK: Lookups for readers

    /// The Photos-library identifiers worth trying for this record on this
    /// device, best first: the record's own local identifier, then this
    /// device's remembered answer for its cloud identifier.
    func candidateLocalIDs(for photo: Photo) -> [String] {
        var ids: [String] = []
        if !Self.ignoresLocalIDs, let own = photo.assetLocalID, !own.isEmpty { ids.append(own) }
        if let cloud = photo.assetCloudID, let mine = cache.entries[cloud], !ids.contains(mine) {
            ids.append(mine)
        }
        return ids
    }

    // MARK: The check

    private func run() async {
        guard let context else { return }
        // One check at a time; a request that arrives meanwhile runs right after.
        if running { runAgain = true; return }
        running = true
        defer {
            running = false
            if runAgain { runAgain = false; refresh(in: .zero) }
        }

        // Plain copies of the few fields the background work needs: SwiftData
        // records belong to the main thread and mustn't be handed to it.
        let refs = (try? context.fetch(FetchDescriptor<Photo>(
            predicate: #Predicate { $0.assetLocalID != nil }))) ?? []
        let items: [ReferenceWork.Item] = refs.compactMap { p in
            let local = p.assetLocalID.flatMap { $0.isEmpty ? nil : $0 }
            let cloud = p.assetCloudID.flatMap { $0.isEmpty ? nil : $0 }
            guard local != nil || cloud != nil else { return nil }
            return ReferenceWork.Item(localID: local, cloudID: cloud, createdAt: p.createdAt)
        }

        let access = PhotosLibrary.status
        guard access == .authorized || access == .limited else {
            // No read access: nothing can be looked up, and nothing is shown.
            report = Report(access: access, total: items.count, unavailable: items.count)
            return
        }
        guard !items.isEmpty else {
            report = Report(access: access)
            return
        }
        watchLibrary()

        let known = cache.entries
        let ignoreLocal = Self.ignoresLocalIDs
        let started = Date()
        let out = await Task.detached(priority: .utility) {
            ReferenceWork.run(items, cache: known, ignoreLocal: ignoreLocal)
        }.value

        // 1. Save the newly found cloud identifiers on their records.
        var wrote = 0
        if !out.newCloudIDs.isEmpty {
            for p in refs {
                // The record may have been deleted while the lookup ran. Reading
                // or writing a deleted SwiftData record crashes the app (and
                // `try?` can't catch it), so check it's still alive first.
                guard p.modelContext != nil else { continue }
                guard p.assetCloudID == nil, let local = p.assetLocalID,
                      let cloud = out.newCloudIDs[local] else { continue }
                p.assetCloudID = cloud
                wrote += 1
            }
            if wrote > 0 { try? context.save() }
        }

        // 2. Keep this device's answers, and tell the grid to retry blank cells.
        if out.cache != cache.entries {
            cache.replace(with: out.cache)
            generation += 1
        }

        report = Report(access: access, total: items.count,
                        unavailable: out.notLinkedYet + out.notFound,
                        notLinkedYet: out.notLinkedYet, notFound: out.notFound)
        log.info("""
            Checked \(items.count) Photos links in \(Date().timeIntervalSince(started), format: .fixed(precision: 2)) s: \
            \(wrote) cloud IDs saved, \(out.backfillLater) to retry, \(out.cache.count) remembered here, \
            \(out.notLinkedYet) not linked yet, \(out.notFound) not found
            """)
    }

    /// Start listening for Photos library changes. Only once access is
    /// granted, so registering can never be what prompts for permission.
    private func watchLibrary() {
        guard watcher == nil else { return }
        let w = LibraryWatcher()
        PHPhotoLibrary.shared().register(w)
        watcher = w
    }

    // MARK: Buttons for Settings → Photos library

    /// Ask for read access. Only from a button the owner tapped.
    func requestAccess() async {
        await PhotosLibrary.requestAuthorization()
        refresh(in: .zero)
    }

    /// Open the system picker for the photos Archipic may see (limited access).
    func presentLimitedPicker() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in
            Task { @MainActor in ReferenceResolver.shared.refresh(in: .zero) }
        }
    }
}

/// Forwards Photos library changes to the resolver. (Photos calls this on a
/// background thread, so it hops to the main thread first.)
private final class LibraryWatcher: NSObject, PHPhotoLibraryChangeObserver {
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in ReferenceResolver.shared.libraryChanged() }
    }
}

// MARK: - The background work

/// The part of the check that talks to Photos. Runs off the main thread, on
/// plain values only.
enum ReferenceWork {
    struct Item: Sendable {
        let localID: String?
        let cloudID: String?
        let createdAt: Date
    }

    struct Outcome: Sendable {
        /// Backfill results: local identifier → cloud identifier.
        var newCloudIDs: [String: String] = [:]
        /// This device's answers after the check: cloud → local identifier.
        var cache: [String: String] = [:]
        /// Cloud identifiers Photos couldn't give yet (usually a brand-new
        /// shot that isn't fully saved); tried again on the next check.
        var backfillLater = 0
        var notLinkedYet = 0
        var notFound = 0
    }

    /// Apple calls the mapping lookups expensive, so they go in batches.
    private static let batch = 200

    static func run(_ items: [Item], cache known: [String: String], ignoreLocal: Bool) -> Outcome {
        var out = Outcome()
        let library = PHPhotoLibrary.shared()

        // Which of the identifiers we hold exist in Photos on this device?
        var wanted = Set<String>()
        for item in items {
            if let local = item.localID { wanted.insert(local) }
            if let cloud = item.cloudID, let mine = known[cloud] { wanted.insert(mine) }
        }
        let present = existing(wanted)

        // 1. Backfill: the local identifier works here, the cloud one is missing.
        let needCloud = Set(items.compactMap { item -> String? in
            guard item.cloudID == nil, let local = item.localID, present.contains(local) else { return nil }
            return local
        })
        for chunk in Array(needCloud).chunks(of: batch) {
            for (local, result) in library.cloudIdentifierMappings(forLocalIdentifiers: chunk) {
                switch result {
                case .success(let cloud): out.newCloudIDs[local] = cloud.stringValue
                case .failure: out.backfillLater += 1   // left empty; next check retries
                }
            }
        }

        // 2. Resolve. Keep remembered answers that still work here (this also
        //    drops answers for records that are gone).
        var cache: [String: String] = [:]
        for item in items {
            if let cloud = item.cloudID, let mine = known[cloud], present.contains(mine) { cache[cloud] = mine }
        }
        func cloudID(of item: Item) -> String? {
            item.cloudID ?? item.localID.flatMap { out.newCloudIDs[$0] }
        }
        func ownWorks(_ item: Item) -> Bool {
            !ignoreLocal && (item.localID.map(present.contains) ?? false)
        }
        // Cloud identifiers to look up, each with a record's date (used to
        // choose between duplicates below).
        var toResolve: [String: Date] = [:]
        for item in items where !ownWorks(item) {
            guard let cloud = cloudID(of: item), cache[cloud] == nil, toResolve[cloud] == nil else { continue }
            toResolve[cloud] = item.createdAt
        }
        for chunk in Array(toResolve.keys).chunks(of: batch) {
            let ids = chunk.map { PHCloudIdentifier(stringValue: $0) }
            for (id, result) in library.localIdentifierMappings(for: ids) {
                let cloud = id.stringValue
                switch result {
                case .success(let mine):
                    cache[cloud] = mine
                case .failure(let error):
                    // "More than one found": the library holds duplicate copies.
                    // Take the one whose date is nearest the record's. It's the
                    // same picture either way.
                    let ns = error as NSError
                    if ns.code == PHPhotosError.Code.multipleIdentifiersFound.rawValue,
                       let candidates = ns.userInfo[PHLocalIdentifiersErrorKey] as? [String],
                       let date = toResolve[cloud],
                       let best = nearest(candidates, to: date) {
                        cache[cloud] = best
                    }
                    // "Not found" (3201) and anything else: try again next time.
                    // On a new device, iCloud Photos may still be downloading it.
                }
            }
        }

        // 3. Count what still can't be shown here, and why.
        for item in items where !ownWorks(item) {
            if let cloud = cloudID(of: item) {
                if cache[cloud] == nil { out.notFound += 1 }
            } else {
                out.notLinkedYet += 1
            }
        }
        out.cache = cache
        return out
    }

    /// The subset of `ids` that Photos can find on this device.
    private static func existing(_ ids: Set<String>) -> Set<String> {
        var found = Set<String>()
        for chunk in Array(ids).chunks(of: 500) {
            PHAsset.fetchAssets(withLocalIdentifiers: chunk, options: nil)
                .enumerateObjects { asset, _, _ in found.insert(asset.localIdentifier) }
        }
        return found
    }

    /// The candidate whose creation date is nearest `date`.
    private static func nearest(_ candidates: [String], to date: Date) -> String? {
        var best: (id: String, gap: TimeInterval)?
        PHAsset.fetchAssets(withLocalIdentifiers: candidates, options: nil).enumerateObjects { asset, _, _ in
            let gap = abs((asset.creationDate ?? .distantPast).timeIntervalSince(date))
            if best == nil || gap < best!.gap { best = (asset.localIdentifier, gap) }
        }
        return best?.id
    }
}

private extension Array {
    func chunks(of size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

// MARK: - This device's answers

/// This device's answers: cloud identifier → this device's local identifier.
/// A small JSON file in Application Support. Never synced, and excluded from
/// backups: the answers are only true for this device's Photos library, so a
/// backup restored onto another phone would carry wrong ones. Losing it is
/// harmless; the next check rebuilds it.
struct ReferenceCache {
    private(set) var entries: [String: String]

    private static var url: URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("PhotosLinks.json")
    }

    static func load() -> ReferenceCache {
        guard let url, let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: String].self, from: data) else {
            return ReferenceCache(entries: [:])
        }
        return ReferenceCache(entries: entries)
    }

    mutating func replace(with new: [String: String]) {
        entries = new
        guard var url = Self.url, let data = try? JSONEncoder().encode(new) else { return }
        try? data.write(to: url, options: .atomic)
        // An atomic write makes a new file, so mark it every time.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
