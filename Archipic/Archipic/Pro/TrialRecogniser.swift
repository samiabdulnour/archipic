#if DEBUG
import UIKit
import CoreLocation

/// What a recogniser gets to see: a smaller copy of the picture and, only when
/// the person turned it on, where it was taken.
struct RecogniserInput: Sendable {
    /// JPEG, at most 1024 px on its long side, drawn fresh so that none of the
    /// original's metadata (place, camera, time) comes along.
    let jpeg: Data
    let location: CLLocationCoordinate2D?
}

/// Anything that can look at a photo and answer. The real one is connected
/// later; the rest of the trial only knows this protocol.
protocol PhotoRecogniser: Sendable {
    var name: String { get }
    /// True when the answers are made up.
    var isSample: Bool { get }
    func recognise(_ input: RecogniserInput) async throws -> TrialGuess
}

enum TrialRecognisers {
    /// The one in use. Swap this line to connect a real one.
    static let current: any PhotoRecogniser = SampleRecogniser()
}

extension RecogniserInput {
    static func picture(from image: UIImage, maxPixel: CGFloat = 1024) -> Data? {
        let long = max(image.size.width, image.size.height) * image.scale
        guard long > 0 else { return nil }
        let shrink = min(1, maxPixel / long) * image.scale
        let size = CGSize(width: (image.size.width * shrink).rounded(), height: (image.size.height * shrink).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1        // one point is one pixel
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.8)
    }
}
#endif
