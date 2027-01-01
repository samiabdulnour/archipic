import AVFoundation

/// Exports a video record cropped to its framing aspect, so a shared/exported
/// file matches what you shot (the stored movie itself is full-sensor; the
/// aspect is a framing crop applied here at export time via a video composition).
enum VideoExport {
    /// Write the video into `folder`, cropped to the shape of its poster frame,
    /// which is how the shot was framed. nil on failure.
    @MainActor static func file(for photo: Photo, in folder: URL) async -> URL? {
        let poster = await PhotoImage.full(for: photo)
        guard photo.modelContext != nil else { return nil }
        let aspect = poster.map { $0.size.width / max(1, $0.size.height) } ?? (3.0 / 4.0)
        let day = photo.createdAt.formatted(.iso8601.year().month().day())
        let out = ShareExporter.freeURL("Archipic \(day)", ext: "mov", in: folder)
        return await croppedFile(for: photo, aspect: aspect, to: out)
    }

    private static func croppedFile(for photo: Photo, aspect: CGFloat, to out: URL) async -> URL? {
        // Resolve the source movie (a temp file for the in-app fallback bytes, or
        // the Photos asset for a reference).
        var tempInput: URL?
        let asset: AVAsset
        if let data = photo.videoData, !data.isEmpty, let url = VideoTools.writeTemp(data) {
            tempInput = url
            asset = AVURLAsset(url: url)
        } else if photo.isReference, let a = await PhotosLibrary.avAsset(for: photo) {
            asset = a
        } else {
            return nil
        }
        defer { if let tempInput { try? FileManager.default.removeItem(at: tempInput) } }

        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let naturalSize = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform),
              let duration = try? await asset.load(.duration) else { return nil }

        // Displayed (oriented) size — .applying uses the transform's rotation/scale,
        // ignoring translation; abs() drops any sign flips from the rotation.
        let displayed = naturalSize.applying(transform)
        let dw = abs(displayed.width), dh = abs(displayed.height)
        guard dw > 0, dh > 0 else { return nil }

        // Centered crop to the target aspect, in displayed coordinates.
        var cw = dw, ch = dh
        if dw / dh > aspect { cw = dh * aspect } else { ch = dw / aspect }
        let ox = ((dw - cw) / 2).rounded(), oy = ((dh - ch) / 2).rounded()

        let comp = AVMutableVideoComposition()
        comp.renderSize = CGSize(width: cw.rounded(), height: ch.rounded())
        comp.frameDuration = CMTime(value: 1, timescale: 30)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        // Orient the frame, then shift the crop region to the render origin.
        layer.setTransform(transform.concatenating(CGAffineTransform(translationX: -ox, y: -oy)), at: .zero)
        instruction.layerInstructions = [layer]
        comp.instructions = [instruction]

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { return nil }
        export.outputURL = out
        export.outputFileType = .mov
        export.videoComposition = comp
        export.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { cont in
            export.exportAsynchronously { cont.resume() }
        }
        return export.status == .completed ? out : nil
    }
}
