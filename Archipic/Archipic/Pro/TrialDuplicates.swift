#if DEBUG
import Foundation

/// Photos that belong together. Two kinds that must not be mixed up: copies of
/// one picture, and different shots of the same thing.
struct DuplicateGroup: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case same, similar }
    enum Reason: String, Codable, Sendable { case favourite, largest, sharpest, earliest }

    var id = UUID()
    var kind: Kind
    /// Photos identifiers, oldest first.
    var members: [String]
    /// The one the phone would keep, and why.
    var suggested: String
    var reason: Reason

    // The person's judgement.
    /// Do these photos belong together? nil until answered.
    var isRight: Bool?
    /// The one the person would keep instead.
    var kept: String?

    var keep: String { kept ?? suggested }
}

/// What is measured about each photo to compare it. Made during a scan and then
/// thrown away: only the groups are saved.
struct PhotoTrace: Sendable {
    let id: String
    let takenAt: Date?
    let isFavourite: Bool
    /// Width times height of the original.
    let pixels: Int
    let aspect: Double
    /// A 16 × 16 grey copy, evened out so that brightness and contrast don't count.
    let grey: [Float]
    /// 64 yes/no answers to "is it brighter to the right here?".
    let hash: UInt64
    /// How crisp the edges are. Only meaningful between shots of the same thing.
    let sharpness: Double
    /// Vision's own description of the picture as a row of numbers. Pictures of
    /// the same thing get rows that are close together.
    let print: [Float]
}

/// Finds the groups. Plain arithmetic, so it can be tested without photos.
///
/// The limits were measured on this Mac (Vision feature print revision 2, whose
/// distance runs from 0 to about 1.4) with 19 free pictures, each also saved
/// again at low quality, halved, cropped by 5% and turned slightly, plus a real
/// series of a house:
/// - Feature prints can't tell a copy from a second shot: a copy saved at low
///   quality was up to 0.57 away, a second shot could be 0.16. So copies are found
///   by comparing tiny grey versions instead. Copies matched 0.9997 or better, a
///   5% crop 0.989 at most.
/// - Shots of the same view were up to 0.47 apart, different pictures 0.56 or more.
enum DuplicateFinder {
    static let sameMatch: Float = 0.995
    static let similarDistance: Float = 0.5
    /// "Similar" only looks this far back in time...
    static let similarWindow: TimeInterval = 10 * 60
    /// ...and at no more than this many photos, so a burst can't slow it down.
    static let similarLookBack = 30

    static func groups(_ traces: [PhotoTrace]) -> [DuplicateGroup] {
        let sorted = traces.sorted { ($0.takenAt ?? .distantPast) < ($1.takenAt ?? .distantPast) }
        let same = sameGroups(sorted)
        // One photo stands in for all its copies, so copies don't show up again as
        // "similar shots".
        let copies = Set(same.flatMap { group in group.members.filter { $0 != group.suggested } })
        return same + similarGroups(sorted.filter { !copies.contains($0.id) })
    }

    // MARK: Same picture

    private static func sameGroups(_ photos: [PhotoTrace]) -> [DuplicateGroup] {
        var links = Links(photos.count)
        // Comparing every pair of 1,000 photos would be half a million comparisons.
        // Copies differ in a few of their 64 answers at most, so when those are cut
        // into 8 pieces at least one piece is identical. Only photos that share a
        // piece are compared, whenever they were saved.
        for piece in 0..<8 {
            let drawers = Dictionary(grouping: photos.indices) { (photos[$0].hash >> (piece * 8)) & 0xFF }
            for drawer in drawers.values {
                for (n, i) in drawer.enumerated() {
                    for j in drawer.dropFirst(n + 1) where links.root(i) != links.root(j) {
                        if isSame(photos[i], photos[j]) { links.join(i, j) }
                    }
                }
            }
        }
        return links.groups().map { members in
            group(.same, members.map { photos[$0] }, order: [.favourite, .largest, .earliest])
        }
    }

    static func isSame(_ a: PhotoTrace, _ b: PhotoTrace) -> Bool {
        guard (a.hash ^ b.hash).nonzeroBitCount <= 7,
              abs(a.aspect / b.aspect - 1) < 0.02, !a.grey.isEmpty, a.grey.count == b.grey.count else { return false }
        var sum: Float = 0
        for i in a.grey.indices { sum += a.grey[i] * b.grey[i] }
        return sum / Float(a.grey.count) >= sameMatch
    }

    // MARK: Similar shots

    private static func similarGroups(_ photos: [PhotoTrace]) -> [DuplicateGroup] {
        var links = Links(photos.count)
        for i in photos.indices {
            guard let taken = photos[i].takenAt else { continue }
            for j in photos[..<i].indices.suffix(similarLookBack).reversed() {
                guard let earlier = photos[j].takenAt, taken.timeIntervalSince(earlier) <= similarWindow else { break }
                if distance(photos[i].print, photos[j].print) <= similarDistance { links.join(i, j) }
            }
        }
        return links.groups().map { members in
            group(.similar, members.map { photos[$0] }, order: [.favourite, .sharpest, .largest, .earliest])
        }
    }

    /// Straight-line distance, the same number Vision's `computeDistance` gives.
    static func distance(_ a: [Float], _ b: [Float]) -> Float {
        guard !a.isEmpty, a.count == b.count else { return .infinity }
        var sum: Float = 0
        for i in a.indices { let d = a[i] - b[i]; sum += d * d }
        return sum.squareRoot()
    }

    // MARK: Which one to keep

    /// Goes through the reasons in order, each time keeping only the best, until one
    /// photo is left. The reason shown is the first that made a difference: that one
    /// is true compared with the whole group. Later ones only settle a tie.
    private static func group(_ kind: DuplicateGroup.Kind, _ photos: [PhotoTrace],
                              order: [DuplicateGroup.Reason]) -> DuplicateGroup {
        var left = photos
        var reason: DuplicateGroup.Reason?
        for next in order {
            let before = left
            switch next {
            case .favourite:
                let favourites = left.filter(\.isFavourite)
                if !favourites.isEmpty { left = favourites }
            case .largest:
                let most = left.map(\.pixels).max() ?? 0
                left = left.filter { $0.pixels == most }
            case .sharpest:
                // Within 10% counts as equally sharp.
                let best = left.map(\.sharpness).max() ?? 0
                left = left.filter { $0.sharpness >= best * 0.9 }
            case .earliest:
                left = Array(left.prefix(1))       // they are in order of time
            }
            if reason == nil, left.count < before.count { reason = next }
            if left.count == 1 { break }
        }
        return DuplicateGroup(kind: kind, members: photos.map(\.id), suggested: left[0].id,
                              reason: reason ?? .earliest)
    }

    // MARK: Scanning again

    /// Puts the groups of a new scan together with the ones from before. What the
    /// person has judged stays, unless the group itself has changed.
    static func merge(_ old: [DuplicateGroup], with new: [DuplicateGroup], scanned: Set<String>) -> [DuplicateGroup] {
        var used = Set<UUID>()
        var out: [DuplicateGroup] = []
        for fresh in new {
            let touching = old.filter { $0.kind == fresh.kind && !Set($0.members).isDisjoint(with: fresh.members) }
            used.formUnion(touching.map(\.id))
            if let unchanged = touching.first(where: { Set($0.members).isSuperset(of: fresh.members) }) {
                if !out.contains(where: { $0.id == unchanged.id }) { out.append(unchanged) }
                continue
            }
            var grown = fresh
            // Keep members this scan didn't look at, such as older photos.
            let outside = touching.flatMap(\.members).filter { !scanned.contains($0) && !fresh.members.contains($0) }
            grown.members = outside + fresh.members
            out.append(grown)
        }
        out += old.filter { !used.contains($0.id) && ($0.isRight != nil || !scanned.isSuperset(of: $0.members)) }
        return out
    }
}

/// Keeps track of what is linked to what, also through others: if A goes with B
/// and B with C, all three are one group.
private struct Links {
    private var parent: [Int]
    init(_ count: Int) { parent = Array(0..<count) }

    mutating func root(_ i: Int) -> Int {
        var i = i
        while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
        return i
    }

    mutating func join(_ a: Int, _ b: Int) {
        let x = root(a), y = root(b)
        parent[max(x, y)] = min(x, y)
    }

    /// Groups of two or more, each in the original order.
    mutating func groups() -> [[Int]] {
        var found: [Int: [Int]] = [:]
        for i in parent.indices { found[root(i), default: []].append(i) }
        return found.values.filter { $0.count > 1 }.sorted { $0[0] < $1[0] }
    }
}
#endif
