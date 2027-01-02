#if DEBUG
import UIKit
import Photos
import Vision

extension TrialVision {
    /// Measures a picture for finding duplicates. nil if Vision failed.
    static func trace(_ image: UIImage, of asset: PHAsset) -> PhotoTrace? {
        trace(image, id: asset.localIdentifier, takenAt: asset.creationDate, isFavourite: asset.isFavorite,
              pixels: asset.pixelWidth * asset.pixelHeight)
    }

    static func trace(_ image: UIImage, id: String, takenAt: Date?, isFavourite: Bool, pixels: Int) -> PhotoTrace? {
        guard let cg = image.cgImage else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        // Revision 2 gives the distances the limits were measured with.
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        guard run(request, on: cg, CGImagePropertyOrientation(image.imageOrientation)),
              let print = request.results?.first, print.elementType == .float else { return nil }
        let numbers = print.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }

        // 256 × 256 grey, drawn from the UIImage so a turned photo comes out upright.
        guard let big = greyPixels(image, side: 256) else { return nil }
        return PhotoTrace(id: id, takenAt: takenAt, isFavourite: isFavourite, pixels: pixels,
                          aspect: image.size.width / max(image.size.height, 1),
                          grey: evened(averaged(big, side: 256, columns: 16, rows: 16)),
                          hash: brighterToTheRight(averaged(big, side: 256, columns: 16, rows: 8)),
                          sharpness: crispness(big, side: 256), print: numbers)
    }

    private static func greyPixels(_ image: UIImage, side: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            else { return false }
            context.interpolationQuality = .high
            // UIKit draws from the top, Core Graphics from the bottom.
            context.translateBy(x: 0, y: CGFloat(side))
            context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context)
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
            UIGraphicsPopContext()
            return true
        }
        return drawn ? pixels : nil
    }

    /// Shrinks by averaging blocks, which hides the traces of saving and resizing.
    private static func averaged(_ pixels: [UInt8], side: Int, columns: Int, rows: Int) -> [[Float]] {
        let w = side / columns, h = side / rows
        return (0..<rows).map { row in
            (0..<columns).map { column in
                var sum = 0
                for y in row * h..<(row + 1) * h {
                    for x in column * w..<(column + 1) * w { sum += Int(pixels[y * side + x]) }
                }
                return Float(sum) / Float(w * h)
            }
        }
    }

    /// Takes out overall brightness and contrast.
    private static func evened(_ rows: [[Float]]) -> [Float] {
        let all = rows.flatMap { $0 }
        let mean = all.reduce(0, +) / Float(all.count)
        let spread = (all.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(all.count)).squareRoot()
        // An almost plain picture has nothing to compare, and matches nothing.
        guard spread > 2 else { return [] }
        return all.map { ($0 - mean) / spread }
    }

    /// 8 rows of 8 comparisons between neighbouring pairs of blocks.
    private static func brighterToTheRight(_ rows: [[Float]]) -> UInt64 {
        var bits: UInt64 = 0
        for row in rows {
            for pair in 0..<8 { bits = bits << 1 | (row[pair * 2] < row[pair * 2 + 1] ? 1 : 0) }
        }
        return bits
    }

    /// The average jump between a pixel and its neighbours. Blur makes it smaller.
    private static func crispness(_ pixels: [UInt8], side: Int) -> Double {
        var sum = 0
        for y in 1..<side - 1 {
            for x in 1..<side - 1 {
                let i = y * side + x
                let around = Int(pixels[i - 1]) + Int(pixels[i + 1]) + Int(pixels[i - side]) + Int(pixels[i + side])
                sum += abs(4 * Int(pixels[i]) - around)
            }
        }
        return Double(sum) / Double((side - 2) * (side - 2))
    }
}
#endif
