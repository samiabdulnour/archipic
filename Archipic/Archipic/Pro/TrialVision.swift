#if DEBUG
import UIKit
import Vision

/// The phone's own look at one photo, with Apple Vision. Nothing leaves it.
enum TrialVision {
    /// Vision sorts pictures into a fixed list of 1,303 labels. These are the ones
    /// that suggest architecture, spelled exactly as Vision spells them (checked
    /// with `supportedIdentifiers`). Whole labels are compared, never parts:
    /// "arch" must not match "archery".
    ///
    /// Windows, doors and other parts are in the list because Vision often isn't
    /// sure enough to say "building", even for Villa Savoye. Its umbrella label
    /// "structure" is left out on purpose: in tests it was 97% sure of a bird's nest.
    static let architectureLabels: Set<String> = [
        // Whole buildings and works
        "building", "apartment", "house_single", "domicile", "skyscraper", "tower", "belltower",
        "clock_tower", "lighthouse", "castle", "monument", "megalith", "obelisk", "pyramid", "ruins",
        "museum", "library", "theater", "auditorium", "stadium", "arena", "hospital", "classroom",
        "storefront", "greenhouse", "hangar", "barn", "silo", "shed", "windmill", "watermill",
        "gazebo", "pergola", "cityscape", "bridge", "tunnel", "dam", "pier", "train_station",
        // Parts
        "arch", "dome", "portal", "door", "window", "stained_glass", "stairs", "escalator", "elevator",
        "roof", "chimney", "balcony", "porch", "patio", "brick", "gargoyle", "fireplace",
        // Inside
        "interior_room", "interior_shop", "living_room", "dining_room", "bedroom", "bathroom_room",
        "kitchen_room",
    ]

    /// At or above this, a photo goes to "Likely architecture". Measured on free
    /// pictures: of 16 buildings, rooms and plans, 13 scored 0.2 or more and 3 would
    /// be missed (a dark stair, a plain floor plan, a villa behind a parked car). None
    /// of 41 pictures of other things reached it. It's a starting point: the trial
    /// is there to find out how good it is on real photos.
    static let threshold = 0.1

    /// How large a picture Vision gets. Its models work on smaller ones anyway.
    static let pixels: CGFloat = 600

    struct Look: Sendable {
        var firstPass: TrialPhoto.FirstPass
        var people: TrialPhoto.PeopleCheck
    }

    /// Slow: call it off the main thread. Each question is asked on its own, so
    /// one failing doesn't spoil the other.
    static func look(at image: UIImage) -> Look {
        guard let cg = image.cgImage else { return Look(firstPass: .failed, people: .unchecked) }
        let turned = CGImagePropertyOrientation(image.imageOrientation)

        let classify = VNClassifyImageRequest()
        let people = VNDetectHumanRectanglesRequest()
        var look = Look(firstPass: .failed, people: .unchecked)
        if run(classify, on: cg, turned) {
            look.firstPass = firstPass(from: (classify.results ?? []).map { ($0.identifier, Double($0.confidence)) })
        }
        if run(people, on: cg, turned) {
            look.people = (people.results ?? []).isEmpty ? .none : .found
        }
        return look
    }

    /// The best architecture label decides.
    static func firstPass(from labels: [(name: String, confidence: Double)]) -> TrialPhoto.FirstPass {
        // No labels at all means Vision didn't work, not that it saw nothing.
        guard !labels.isEmpty else { return .failed }
        let hits = labels.filter { architectureLabels.contains($0.name) }
        guard let best = hits.max(by: { $0.confidence < $1.confidence }) else {
            return .init(group: .unlikely, confidence: 0, label: nil)
        }
        // "portal" is Vision's word for doors and windows together and scores the same
        // as the one it found, so show that one instead.
        let telling = hits.first { $0.confidence >= best.confidence - 0.01 && $0.name != "portal" } ?? best
        return .init(group: best.confidence >= threshold ? .likely : .unlikely,
                     confidence: best.confidence, label: telling.name)
    }

    /// True if Vision managed to answer.
    private static func run(_ request: VNRequest, on cg: CGImage, _ turned: CGImagePropertyOrientation) -> Bool {
        do {
            try VNImageRequestHandler(cgImage: cg, orientation: turned).perform([request])
            return request.results != nil
        } catch {
            return false
        }
    }
}

extension TrialPhoto.FirstPass {
    static let failed = TrialPhoto.FirstPass(group: .unchecked, confidence: 0, label: nil)
}

private extension CGImagePropertyOrientation {
    /// UIKit and Vision number the eight ways a picture can be turned differently.
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
#endif
