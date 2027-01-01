import ImageIO
import UniformTypeIdentifiers
import UIKit

/// Exports a Photo to a JPEG file with its tags written into the image metadata
/// — IPTC keywords + caption, title, creator, star rating — plus the original
/// capture date and GPS (unless stripped). So the archive's tags survive an
/// export into Lightroom / Bridge / InDesign instead of being left behind.
/// On-device, ImageIO only, no new dependency.
enum PhotoExport {
    struct Output {
        let url: URL
        /// True when the original couldn't be loaded (it's in iCloud and we're
        /// offline), so this was made from the smaller copy on the device.
        let isReduced: Bool
    }

    /// Write a full-size JPEG with the photo's edits and tags into `folder`.
    /// nil if the pixels can't be loaded or the file can't be written.
    @MainActor static func jpeg(for photo: Photo, includeGPS: Bool, in folder: URL) async -> Output? {
        // Read everything off the record first, here on the main actor: it could be
        // deleted while the original is downloading.
        let props = metadata(for: photo, includeGPS: includeGPS)
        let name = exportName(for: photo)
        let edits = EditRecipe(photo)

        if let data = await PhotoImage.originalData(for: photo),
           let url = await write(data, edits: edits, props: props, name: name, in: folder) {
            return Output(url: url, isReduced: false)
        }
        guard photo.modelContext != nil, let image = await PhotoImage.full(for: photo),
              let cg = image.cgImage else { return nil }
        let url = await Task.detached(priority: .userInitiated) {
            encode(cg, props: props, name: name, in: folder)
        }.value
        return url.map { Output(url: $0, isReduced: true) }
    }

    /// Decode, apply the edits and encode, away from the main thread so the
    /// progress box keeps moving. The full-size bitmap lives only in here.
    private nonisolated static func write(_ data: Data, edits: EditRecipe, props: [CFString: Any],
                                          name: String, in folder: URL) async -> URL? {
        await Task.detached(priority: .userInitiated) {
            autoreleasepool { () -> URL? in
                guard let upright = fullSize(data) else { return nil }
                guard edits.hasEdits else { return encode(upright, props: props, name: name, in: folder) }
                // A colour look is heavy on memory, so it gets the same 4096-pixel
                // limit the camera uses. Crop and straighten alone keep every pixel.
                let limit: CGFloat = edits.look == .original ? .greatestFiniteMagnitude : 4096
                guard let edited = PhotoEdits.render(UIImage(cgImage: upright), edits, maxPixel: limit).cgImage
                else { return nil }
                return encode(edited, props: props, name: name, in: folder)
            }
        }.value
    }

    /// The whole picture at its own size, turned the right way up.
    private nonisolated static func fullSize(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // The "thumbnail" call is the one that applies the camera's rotation flag;
        // asking for the full side length makes it a full-size decode.
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    private nonisolated static func encode(_ cg: CGImage, props: [CFString: Any], name: String, in folder: URL) -> URL? {
        let url = ShareExporter.freeURL(name, ext: "jpg", in: folder)
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? url : nil
    }

    private static func metadata(for photo: Photo, includeGPS: Bool) -> [CFString: Any] {
        let t = photo.humanTags
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]

        // Original capture date (EXIF + TIFF), "yyyy:MM:dd HH:mm:ss".
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let dateStr = df.string(from: photo.createdAt)
        props[kCGImagePropertyExifDictionary] = [
            kCGImagePropertyExifDateTimeOriginal: dateStr,
            kCGImagePropertyExifDateTimeDigitized: dateStr,
        ]
        var tiff: [CFString: Any] = [kCGImagePropertyTIFFDateTime: dateStr]
        if let note = t.note?.trimmed, !note.isEmpty { tiff[kCGImagePropertyTIFFImageDescription] = note }
        if let creator = t.creator?.trimmed, !creator.isEmpty { tiff[kCGImagePropertyTIFFArtist] = creator }
        props[kCGImagePropertyTIFFDictionary] = tiff

        // IPTC: keywords, caption, title (Object Name), creator (By-line), rating.
        var iptc: [CFString: Any] = [:]
        let kw = keywords(for: photo)
        if !kw.isEmpty { iptc[kCGImagePropertyIPTCKeywords] = kw }
        if let note = t.note?.trimmed, !note.isEmpty { iptc[kCGImagePropertyIPTCCaptionAbstract] = note }
        if let title = t.title?.trimmed, !title.isEmpty { iptc[kCGImagePropertyIPTCObjectName] = title }
        if let creator = t.creator?.trimmed, !creator.isEmpty { iptc[kCGImagePropertyIPTCByline] = [creator] }
        if let r = t.rating, r > 0 { iptc[kCGImagePropertyIPTCStarRating] = r }
        if !iptc.isEmpty { props[kCGImagePropertyIPTCDictionary] = iptc }

        // GPS (kept by default; the owner can strip it for public sharing).
        if includeGPS, let lat = photo.latitude, let lon = photo.longitude {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(lat),
                kCGImagePropertyGPSLatitudeRef: lat >= 0 ? "N" : "S",
                kCGImagePropertyGPSLongitude: abs(lon),
                kCGImagePropertyGPSLongitudeRef: lon >= 0 ? "E" : "W",
            ]
        }
        return props
    }

    /// Flatten the taxonomy + free keywords into a de-duplicated keyword list.
    private static func keywords(for photo: Photo) -> [String] {
        let t = photo.humanTags
        var kw: [String?] = [t.type, t.typology, t.room, t.elementCategory, t.element,
                             t.graphicKind, t.place, photo.project]
        kw += (t.concepts + t.materials + t.colors + t.visual + t.keywords).map { Optional($0) }
        let cleaned = kw.compactMap { $0?.trimmed }.filter { !$0.isEmpty }
        var seen = Set<String>()
        return cleaned.filter { seen.insert($0.lowercased()).inserted }
    }

    /// A readable filename: the plate's title/typology + the capture date.
    private static func exportName(for photo: Photo) -> String {
        let t = photo.humanTags
        let base = [t.title, t.typology, t.element, t.type?.capitalized]
            .compactMap { $0?.trimmed }.first(where: { !$0.isEmpty }) ?? "Archipic"
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        return "\(base) \(df.string(from: photo.createdAt))".replacingOccurrences(of: "/", with: "-")
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
