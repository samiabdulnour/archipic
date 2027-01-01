import UIKit
import CoreImage
import Metal

/// A photo's edit settings, copied off the record. Lets an edit be drawn on a
/// background thread without touching the database object from there.
struct EditRecipe: Sendable {
    let hasEdits: Bool
    let look: CameraLook
    let keystone: Double
    let rotation: Int
    let straighten: Double
    let crop: CGRect          // 0…1, top-left origin

    init(_ photo: Photo) {
        hasEdits = photo.hasEdits
        look = CameraLook(rawValue: photo.editLookRaw ?? "") ?? .original
        keystone = photo.editKeystone
        rotation = photo.editRotation
        straighten = photo.editStraighten
        crop = CGRect(x: photo.cropX, y: photo.cropY, width: photo.cropW, height: photo.cropH)
    }
}

/// Applies a photo's non-destructive edits (rotation → crop → tilt → colour look)
/// to a source image. A no-op when the photo has no edits, so untouched photos
/// pay nothing. The original pixels are never modified.
enum PhotoEdits {
    private static let ctx: CIContext = {
        let opts: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let dev = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: dev, options: opts) }
        return CIContext(options: opts)
    }()

    static func render(_ base: UIImage, _ photo: Photo) -> UIImage {
        render(base, EditRecipe(photo))
    }

    /// `maxPixel` limits the longest side. The default suits the screen; sharing
    /// asks for more (see PhotoExport).
    static func render(_ base: UIImage, _ photo: EditRecipe, maxPixel: CGFloat = 2048) -> UIImage {
        guard photo.hasEdits else { return base }
        let up = normalizedUp(base)
        guard let cg = up.cgImage else { return base }
        var ci = CIImage(cgImage: cg)

        // Cap resolution before the memory-heavy look/grain pipeline — an uncapped
        // full-res frame OOMs createCGImage exactly as the editor did.
        let longest = max(ci.extent.width, ci.extent.height)
        if longest > maxPixel {
            let f = maxPixel / longest
            ci = ci.transformed(by: CGAffineTransform(scaleX: f, y: f))
        }

        // 1) Rotation (clockwise on screen → negative angle in CI's y-up space).
        if photo.rotation % 360 != 0 {
            let rad = -CGFloat(photo.rotation) * .pi / 180
            ci = ci.transformed(by: CGAffineTransform(rotationAngle: rad))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
        }

        // 1.5) Fine straighten — small-angle rotation + inscribed-rect auto-crop so
        //      the frame stays filled and no black corners appear.
        if photo.straighten != 0 {
            let θ = abs(CGFloat(photo.straighten)) * .pi / 180
            let signedθ = CGFloat(photo.straighten) * .pi / 180
            let origW = ci.extent.width, origH = ci.extent.height
            ci = ci.transformed(by: CGAffineTransform(rotationAngle: signedθ))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
            // Largest inscribed rect of the same aspect ratio inside the rotated frame:
            //   s = 1 / (ar * sin(θ) + cos(θ))   where ar = max/min dimension
            let ar = max(origW, origH) / min(origW, origH)
            let s = max(0.1, 1.0 / (ar * sin(θ) + cos(θ)))
            let iW = origW * s, iH = origH * s
            let bw = ci.extent.width, bh = ci.extent.height
            ci = ci.cropped(to: CGRect(x: (bw - iW) / 2, y: (bh - iH) / 2, width: iW, height: iH))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
        }

        // 2) Crop — normalised rect with a top-left origin; CI is y-up so flip Y.
        let e = ci.extent
        if photo.crop.minX > 0.0001 || photo.crop.minY > 0.0001 || photo.crop.width < 0.9999 || photo.crop.height < 0.9999 {
            let cw = CGFloat(photo.crop.width) * e.width
            let ch = CGFloat(photo.crop.height) * e.height
            let cx = e.minX + CGFloat(photo.crop.minX) * e.width
            let cy = e.minY + (e.height - CGFloat(photo.crop.minY) * e.height - ch)
            ci = ci.cropped(to: CGRect(x: cx, y: cy, width: cw, height: ch))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX, y: -ci.extent.minY))
        }

        // 3) Tilt + colour look — the same engine as the live camera.
        ci = CameraProcessing.apply(to: ci, keystone: photo.keystone, look: photo.look, grain: true)

        guard let outCG = ctx.createCGImage(ci, from: ci.extent) else { return up }
        ctx.clearCaches()
        return UIImage(cgImage: outCG)
    }

    /// Redraw to `.up` so pixel-space crop/rotate behave predictably.
    private static func normalizedUp(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = image.scale  // don't 3× the pixels
        let r = UIGraphicsImageRenderer(size: image.size, format: fmt)
        return r.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
    }
}
