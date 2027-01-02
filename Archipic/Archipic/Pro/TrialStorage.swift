#if DEBUG
import Foundation

/// Everything the trial remembers, as written to its file.
struct TrialData: Codable, Equatable, Sendable {
    var photos: [TrialPhoto] = []
    /// Whether a recogniser may get the photo's location. Off until turned on.
    var sendLocation = false
    /// Where labelling stopped, to carry on from there.
    var labelling: String?
    /// Groups of copies and similar shots.
    var duplicates: [DuplicateGroup]?
    /// Photos of the last scan that Vision couldn't compare with others.
    var notCompared: Int?
}

/// Reads and writes the trial's one JSON file. It sits in the app's own
/// Application Support folder, away from the archive, which lives elsewhere
/// (the App Group folder). It is not backed up or synced.
struct TrialStorage: Sendable {
    let file: URL

    static let standard = TrialStorage(
        file: URL.applicationSupportDirectory.appending(path: "archipic-pro-trial.json"))

    /// An empty trial when there is no file yet. Throws when there is a file but
    /// it can't be read, so that it is never mistaken for empty and overwritten.
    func load() throws -> TrialData {
        guard FileManager.default.fileExists(atPath: file.path) else { return TrialData() }
        return try JSONDecoder().decode(TrialData.self, from: Data(contentsOf: file))
    }

    func save(_ data: TrialData) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        // "Atomic" writes a new file and swaps it in, so a crash can't leave half.
        try JSONEncoder().encode(data).write(to: file, options: .atomic)
        // The swapped-in file is new, so it has to be marked again every time.
        var marked = file
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try marked.setResourceValues(flags)
    }

    func delete() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }
}
#endif
