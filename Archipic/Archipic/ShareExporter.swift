import SwiftUI
import UIKit

/// Turns photos and videos from the archive into files and hands them to the
/// system share sheet. Used by the gallery (one photo or a selection) and by the
/// photo's own page, so both share exactly the same files.
///
/// In plain words: files are written one after another, never all at once, so a
/// large selection needs disk space but not memory. While that runs, the owner
/// sees how far it has got and can stop it. If something can't be shared as it
/// should be, they are told before the share sheet opens.
@MainActor
@Observable
final class ShareExporter {
    /// "3 of 12" while files are being prepared; nil when idle.
    private(set) var progress: (current: Int, total: Int)?
    /// The finished files. Setting this opens the share sheet.
    var ready: ShareBatch?
    /// Set when some files are missing or smaller than the original.
    var problem: Problem?

    struct ShareBatch: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    struct Problem {
        /// Couldn't be prepared at all.
        var failed = 0
        /// The original couldn't be downloaded, so the on-device copy was used.
        var reduced = 0
        /// What can still be shared.
        var urls: [URL]

        var message: String {
            var lines: [String] = []
            if failed > 0 {
                lines.append(failed == 1 ? "1 item couldn't be prepared."
                                         : "\(failed) items couldn't be prepared.")
            }
            if reduced > 0 {
                lines.append(reduced == 1 ? "1 photo is smaller than its original."
                                          : "\(reduced) photos are smaller than their originals.")
            }
            lines.append("They may still be in iCloud. Check your connection and try again.")
            return lines.joined(separator: " ")
        }
    }

    var isWorking: Bool { progress != nil }

    @ObservationIgnored private var task: Task<Void, Never>?

    func share(_ photos: [Photo], includeGPS: Bool) {
        guard !photos.isEmpty, !isWorking else { return }
        progress = (1, photos.count)
        task = Task { await prepare(photos, includeGPS: includeGPS) }
    }

    /// Stop preparing. The file in hand finishes in the background and is ignored.
    func cancel() {
        task?.cancel()
        task = nil
        progress = nil
    }

    private func prepare(_ photos: [Photo], includeGPS: Bool) async {
        guard let folder = Self.makeFolder() else {
            progress = nil
            problem = Problem(failed: photos.count, urls: [])
            return
        }
        var urls: [URL] = []
        var failed = 0, reduced = 0
        for (i, photo) in photos.enumerated() {
            if Task.isCancelled { break }
            progress = (i + 1, photos.count)
            // Deleted on another device while we were working: reading it would trap.
            guard photo.modelContext != nil else { failed += 1; continue }
            if photo.isVideo {
                if let url = await VideoExport.file(for: photo, in: folder) { urls.append(url) } else { failed += 1 }
            } else if let out = await PhotoExport.jpeg(for: photo, includeGPS: includeGPS, in: folder) {
                urls.append(out.url)
                if out.isReduced { reduced += 1 }
            } else {
                failed += 1
            }
        }
        if Task.isCancelled {
            // `cancel()` already cleared the progress, and a new share may be
            // running by now, so only tidy up this run's own files.
            try? FileManager.default.removeItem(at: folder)
            return
        }
        progress = nil
        task = nil
        if failed > 0 || reduced > 0 {
            problem = Problem(failed: failed, reduced: reduced, urls: urls)
        } else {
            ready = ShareBatch(urls: urls)
        }
    }

    // MARK: Temporary files

    private nonisolated static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)
    }

    /// A fresh folder per share. Earlier ones are removed here rather than when
    /// the share sheet closes, because the receiving app may still be reading.
    private static func makeFolder() -> URL? {
        removeOldFiles()
        let url = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch { return nil }
    }

    /// Full-size files add up, so this also runs when the app starts.
    nonisolated static func removeOldFiles() {
        try? FileManager.default.removeItem(at: root)
    }

    /// `name.ext`, or `name 2.ext` when that's taken. Two photos with the same tag
    /// and date used to get the same file name, and the second replaced the first.
    nonisolated static func freeURL(_ name: String, ext: String, in folder: URL) -> URL {
        var url = folder.appendingPathComponent("\(name).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) \(n).\(ext)")
            n += 1
        }
        return url
    }
}

private struct ShareExporterUI: ViewModifier {
    @Bindable var exporter: ShareExporter

    func body(content: Content) -> some View {
        content
            .overlay {
                if let p = exporter.progress {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(p.total == 1 ? "Preparing…" : "Preparing \(p.current) of \(p.total)…")
                            .font(.subheadline).monospacedDigit()
                        Button("Cancel") { exporter.cancel() }
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .sheet(item: $exporter.ready) { ActivityView(items: $0.urls) }
            .alert(exporter.problem?.urls.isEmpty == true ? "Couldn't prepare the files" : "Not everything is ready", isPresented: Binding(
                get: { exporter.problem != nil }, set: { if !$0 { exporter.problem = nil } }),
                   presenting: exporter.problem) { problem in
                if problem.urls.isEmpty {
                    Button("OK", role: .cancel) {}
                } else {
                    Button("Share anyway") { exporter.ready = .init(urls: problem.urls) }
                    Button("Cancel", role: .cancel) {}
                }
            } message: { Text($0.message) }
    }
}

extension View {
    /// The progress box, the share sheet and the "something's missing" question.
    func shareExporter(_ exporter: ShareExporter) -> some View {
        modifier(ShareExporterUI(exporter: exporter))
    }
}
