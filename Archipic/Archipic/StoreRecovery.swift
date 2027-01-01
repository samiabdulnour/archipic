import Foundation
import SQLite3

/// The safety net for a damaged archive file.
///
/// Used only after the archive has failed to open. If the file really is damaged,
/// it is set aside so a fresh one can open and fill up again from iCloud. A full
/// disk or a file that is briefly unreadable leaves everything where it is:
/// setting a healthy archive aside would hide photos for no reason.
enum StoreRecovery {
    /// True from the moment an archive is set aside until the user has read about it.
    static let noticeKey = "archiveWasSetAside"

    /// Asks SQLite, the database inside the archive file, whether the file is damaged.
    /// Only a clear "yes" counts. Any other trouble (can't open, locked, disk full) is a "no".
    static func isDamaged(_ store: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: store.path) else { return false }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        // Read-only, so looking can't change anything.
        let opened = sqlite3_open_v2(store.path, &db, SQLITE_OPEN_READONLY, nil)
        guard opened == SQLITE_OK else { return meansDamage(opened) }
        sqlite3_busy_timeout(db, 2000)

        var check: OpaquePointer?
        defer { sqlite3_finalize(check) }
        let prepared = sqlite3_prepare_v2(db, "PRAGMA quick_check(1)", -1, &check, nil)
        guard prepared == SQLITE_OK else { return meansDamage(prepared) }

        // The check answers with one row: "ok", or the first problem it found.
        let step = sqlite3_step(check)
        guard step == SQLITE_ROW else { return meansDamage(step) }
        guard let text = sqlite3_column_text(check, 0) else { return false }
        return String(cString: text) != "ok"
    }

    private static func meansDamage(_ code: Int32) -> Bool {
        // The low byte is the main code; the rest is detail.
        let main = code & 0xFF
        return main == SQLITE_CORRUPT || main == SQLITE_NOTADB
    }

    /// Moves the archive and the files that belong to it into a folder beside it,
    /// `default.store.corrupt-<time>`. Nothing is deleted, and the files keep their
    /// names so the archive can still be opened by hand. If any file won't move,
    /// the others go back and this throws.
    static func setAside(_ store: URL) throws {
        let fm = FileManager.default
        let folder = store.deletingLastPathComponent()
        let name = store.lastPathComponent
        let stem = store.deletingPathExtension().lastPathComponent
        let aside = folder.appendingPathComponent("\(name).corrupt-\(Int(Date().timeIntervalSince1970))")
        try fm.createDirectory(at: aside, withIntermediateDirectories: false)

        // The -wal file holds the newest changes. It goes before the store, because
        // SQLite deletes a -wal it finds without its store. The last two are folders:
        // the full-size image data, and files waiting for iCloud.
        let pieces = ["\(name)-wal", "\(name)-shm", name, ".\(stem)_SUPPORT", "\(stem)_ckAssets"]
        var moved: [String] = []
        do {
            for piece in pieces {
                let source = folder.appendingPathComponent(piece)
                guard fm.fileExists(atPath: source.path) else { continue }
                try fm.moveItem(at: source, to: aside.appendingPathComponent(piece))
                moved.append(piece)
            }
        } catch {
            for piece in moved.reversed() {
                try? fm.moveItem(at: aside.appendingPathComponent(piece),
                                 to: folder.appendingPathComponent(piece))
            }
            throw error
        }
        UserDefaults.standard.set(true, forKey: noticeKey)
    }
}
