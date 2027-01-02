#if DEBUG
import SwiftUI
import Photos

/// What the trial's screens share: the data, the running scan, and saving.
/// There is only one, so a scan that is still running when the screen closes
/// can't end up writing over a second copy.
@MainActor @Observable
final class TrialModel {
    static let shared = TrialModel()

    enum Phase: Equatable { case idle, starting, scanning(done: Int, total: Int), comparing }

    private(set) var data = TrialData()
    private(set) var phase = Phase.idle
    /// What the last scan came to, or what went wrong.
    private(set) var scanNote: String?
    /// The file exists but can't be read. Nothing is saved until it is deleted,
    /// so a damaged file is never overwritten.
    private(set) var isUnreadable = false
    private(set) var saveFailed = false
    private(set) var access = PhotosLibrary.status

    private let storage = TrialStorage.standard
    private var isLoaded = false
    private var scanTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?

    // MARK: Reading

    /// Newest first.
    var photos: [TrialPhoto] { data.photos }
    var testSet: [TrialPhoto] { data.photos.filter(\.inTestSet) }
    var labelled: [TrialPhoto] { testSet.filter { $0.answer != nil } }
    var isScanning: Bool { phase != .idle }

    func photo(_ id: String) -> TrialPhoto? { data.photos.first { $0.id == id } }

    // MARK: Loading and saving

    func load() {
        access = PhotosLibrary.status
        guard !isLoaded else { return }
        isLoaded = true
        do { data = try storage.load() } catch { isUnreadable = true }
    }

    func refreshAccess() { access = PhotosLibrary.status }

    /// Save half a second after the last change, so typing doesn't write the file
    /// for every letter.
    func saveSoon() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { save() }
        }
    }

    func save() {
        saveTask?.cancel()
        guard !isUnreadable else { return }
        do { try storage.save(data); saveFailed = false } catch { saveFailed = true }
    }

    func update(_ id: String, _ change: (inout TrialPhoto) -> Void) {
        guard let i = data.photos.firstIndex(where: { $0.id == id }) else { return }
        change(&data.photos[i])
        saveSoon()
    }

    func setSendLocation(_ on: Bool) { data.sendLocation = on; save() }
    func setLabelling(_ id: String?) { data.labelling = id; saveSoon() }

    /// Removes the trial's own file and nothing else.
    func deleteAll() {
        cancelScan()
        saveTask?.cancel()
        do {
            try storage.delete()
            data = TrialData()
            isUnreadable = false
            saveFailed = false
            scanNote = nil
        } catch { saveFailed = true }
    }

    // MARK: Review

    /// Move a photo to the other group. Moving it back takes the correction back.
    func move(_ id: String) {
        update(id) { photo in
            let target: TrialPhoto.Group = photo.group == .likely ? .unlikely : .likely
            photo.movedTo = target == photo.firstPass.group ? nil : target
            photo.reviewed = true
        }
    }

    /// The person has looked at all of them: those left in place are right too.
    func markAllReviewed() {
        // "Couldn't check" stays open until it is moved; there is nothing to agree with.
        for i in data.photos.indices where data.photos[i].group != .unchecked { data.photos[i].reviewed = true }
        save()
    }

    func setInTestSet(_ id: String, _ on: Bool) { update(id) { $0.inTestSet = on } }

    /// Adds the whole "Likely" group, except photos that may show a person and
    /// extra copies of one picture, so a copy doesn't count twice. Those only go in
    /// when chosen one by one.
    func chooseAllLikely() {
        let copies = Set(duplicates.filter { $0.kind == .same && $0.isRight != false }
            .flatMap { group in group.members.filter { $0 != group.keep } })
        for i in data.photos.indices where data.photos[i].group == .likely && data.photos[i].people == .none
            && !copies.contains(data.photos[i].id) {
            data.photos[i].inTestSet = true
        }
        save()
    }

    func clearTestSet() {
        for i in data.photos.indices { data.photos[i].inTestSet = false }
        save()
    }

    // MARK: Duplicates

    var duplicates: [DuplicateGroup] { data.duplicates ?? [] }

    func judge(_ id: UUID, _ change: (inout DuplicateGroup) -> Void) {
        guard let i = data.duplicates?.firstIndex(where: { $0.id == id }) else { return }
        change(&data.duplicates![i])
        saveSoon()
    }

    // MARK: Scanning

    func scan(_ period: TrialScanner.Period, limit: Int) {
        guard phase == .idle, !isUnreadable else { return }
        phase = .starting
        scanNote = nil
        scanTask = Task { await runScan(period, limit: limit) }
    }

    /// Stops right away. Photos checked so far are kept.
    func cancelScan() {
        guard phase != .idle else { return }
        scanTask?.cancel()
        scanNote = "Stopped. What was checked so far is kept. Duplicates are only found in a full scan."
        phase = .idle
        sortPhotos()
        save()
    }

    private func runScan(_ period: TrialScanner.Period, limit: Int) async {
        access = await PhotosLibrary.requestAuthorization()
        guard !Task.isCancelled else { return }
        guard access == .authorized || access == .limited else { phase = .idle; return }

        let found = await Task.detached(priority: .userInitiated) {
            TrialScanner.candidates(period, limit: limit)
        }.value
        guard !Task.isCancelled else { return }
        guard !found.assets.isEmpty else {
            phase = .idle
            scanNote = found.screenshots > 0 ? "Only screenshots in this period, and those are skipped."
                                             : "No photos in this period."
            return
        }

        // Photos checked before keep their corrections. Failed ones get another try.
        let known = Set(data.photos.filter { $0.firstPass.group != .unchecked }.map(\.id))
        var added = 0
        var traces: [PhotoTrace] = []
        for (i, asset) in found.assets.enumerated() {
            phase = .scanning(done: i, total: found.assets.count)
            let isKnown = known.contains(asset.localIdentifier)
            let checked = await Task.detached(priority: .userInitiated) {
                await TrialScanner.check(asset, isKnown: isKnown)
            }.value
            // Cancel may have come while this photo was being checked.
            guard !Task.isCancelled else { return }
            if let trace = checked.trace { traces.append(trace) }
            guard let photo = checked.photo else { continue }
            add(photo)
            added += 1
            if added % 25 == 0 { save() }
        }

        // With everything measured, see what belongs together.
        phase = .comparing
        let (measured, before, scanned) = (traces, duplicates, Set(found.assets.map(\.localIdentifier)))
        let groups = await Task.detached(priority: .userInitiated) {
            DuplicateFinder.merge(before, with: DuplicateFinder.groups(measured), scanned: scanned)
        }.value
        guard !Task.isCancelled else { return }
        data.duplicates = groups
        data.notCompared = found.assets.count - traces.count
        sortPhotos()
        phase = .idle
        save()
        scanNote = "New photos checked: \(added). Screenshots skipped: \(found.screenshots)."
    }

    private func sortPhotos() {
        data.photos.sort { ($0.takenAt ?? .distantPast) > ($1.takenAt ?? .distantPast) }
    }

    private func add(_ photo: TrialPhoto) {
        if let i = data.photos.firstIndex(where: { $0.id == photo.id }) {
            data.photos[i].firstPass = photo.firstPass
            data.photos[i].people = photo.people
            if data.photos[i].movedTo == photo.firstPass.group { data.photos[i].movedTo = nil }
        } else {
            data.photos.append(photo)
        }
    }

    // MARK: Labelling

    func saveDraft(_ id: String, _ draft: TrialAnswer?) { update(id) { $0.draft = draft } }

    func saveAnswer(_ id: String, _ answer: TrialAnswer) {
        update(id) { photo in
            if photo.answer != nil, photo.answer != answer, photo.guess?.isSample == false { photo.answerChangedAfterGuess = true }
            photo.answer = answer
            photo.draft = nil
        }
        save()
    }

    // MARK: Recogniser

    /// Ask the recogniser about one photo. Only after the right answer is saved,
    /// so the guess can't colour it.
    func recognise(_ id: String) async throws {
        guard photo(id)?.answer != nil else { return }
        guard let asset = TrialScanner.asset(id),
              let image = await TrialScanner.picture(asset, maxPixel: 1024),
              let jpeg = RecogniserInput.picture(from: image) else { throw CocoaError(.fileReadUnknown) }
        let input = RecogniserInput(jpeg: jpeg, location: data.sendLocation ? asset.location?.coordinate : nil)
        let guess = TrialSuggestion.checked(try await TrialRecognisers.current.recognise(input))
        update(id) { $0.guess = guess; $0.confirmed = nil }
        save()
    }

    func confirm(_ id: String, _ field: TrialField, _ value: [String], _ how: TrialConfirmed.How) {
        update(id) { $0.confirmed = TrialSuggestion.confirming(field, value, how, in: $0) }
    }

    func acceptAll(_ id: String) {
        update(id) { $0.confirmed = TrialSuggestion.acceptingAll(in: $0) }
        save()
    }

    func undo(_ id: String, _ field: TrialField) { update(id) { $0.confirmed?[field] = nil } }
}
#endif
