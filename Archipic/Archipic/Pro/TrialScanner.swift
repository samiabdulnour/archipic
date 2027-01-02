#if DEBUG
import Photos
import UIKit

/// Finds the photos to check in Apple Photos, and checks them. Only reads.
enum TrialScanner {
    enum Period: String, CaseIterable, Identifiable {
        case month, quarter, year, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .month: return "Last 30 days"
            case .quarter: return "Last 90 days"
            case .year: return "Last year"
            case .all: return "All photos"
            }
        }
        var start: Date? {
            let calendar = Calendar.current
            switch self {
            case .month: return calendar.date(byAdding: .day, value: -30, to: .now)
            case .quarter: return calendar.date(byAdding: .day, value: -90, to: .now)
            case .year: return calendar.date(byAdding: .year, value: -1, to: .now)
            case .all: return nil
            }
        }
    }

    struct Candidates {
        var assets: [PHAsset] = []
        var screenshots = 0
    }

    /// The newest photos of a period, up to `limit`. Screenshots are skipped.
    static func candidates(_ period: Period, limit: Int) -> Candidates {
        var out = Candidates()
        let start = period.start
        PhotosLibrary.fetchImages().enumerateObjects { asset, _, stop in
            if let start {
                // Newest first, so the first older photo ends the search.
                guard let taken = asset.creationDate else { return }
                if taken < start { stop.pointee = true; return }
            }
            if asset.mediaSubtypes.contains(.photoScreenshot) { out.screenshots += 1; return }
            out.assets.append(asset)
            if out.assets.count >= limit { stop.pointee = true }
        }
        return out
    }

    struct Checked: Sendable {
        /// nil when the photo was already checked in an earlier scan.
        var photo: TrialPhoto?
        /// For finding duplicates. nil when Vision couldn't measure it.
        var trace: PhotoTrace?
    }

    /// Check one photo. One that can't be loaded is kept as "Couldn't check".
    /// A photo that is already known is only measured for duplicates again.
    static func check(_ asset: PHAsset, isKnown: Bool) async -> Checked {
        let image = await picture(asset, maxPixel: TrialVision.pixels)
        // The pool frees each picture right away, instead of after the whole scan.
        return autoreleasepool {
            var out = Checked()
            if !isKnown {
                let look = image.map(TrialVision.look) ?? TrialVision.Look(firstPass: .failed, people: .unchecked)
                out.photo = TrialPhoto(id: asset.localIdentifier, takenAt: asset.creationDate,
                                       firstPass: look.firstPass, people: look.people)
            }
            out.trace = image.flatMap { TrialVision.trace($0, of: asset) }
            return out
        }
    }

    static func asset(_ id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// A small picture, or nil if Photos hasn't delivered one in 20 seconds. Photos
    /// may have to get it from iCloud, and one that never arrives mustn't hold up
    /// the rest.
    static func picture(_ asset: PHAsset, maxPixel: CGFloat) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let answer = FirstAnswer(continuation)
            Task.detached { answer.give(await PhotosLibrary.image(asset: asset, maxPixel: maxPixel)) }
            Task.detached { try? await Task.sleep(for: .seconds(20)); answer.give(nil) }
        }
    }

    /// Passes on whichever answer comes first and ignores the other.
    private final class FirstAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<UIImage?, Never>?
        init(_ c: CheckedContinuation<UIImage?, Never>) { continuation = c }
        func give(_ image: UIImage?) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: image)
        }
    }
}
#endif
