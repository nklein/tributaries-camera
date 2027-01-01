import Foundation

/// Something found in one frame, with no ID yet.
public struct Sighting: Sendable, Equatable {
    public var center: Point
    /// About how big it is, in the same units: a face's height, or a palm's length.
    /// Nil if unknown.
    public var size: Double?
    /// What it looks like, as shares that add up to 1, such as how much of each color
    /// its clothing has. Nil if that can't be told in this frame.
    public var look: [Double]?

    public init(center: Point, size: Double? = nil, look: [Double]? = nil) {
        self.center = center
        self.size = size
        self.look = look
    }
}

/// Something with an ID.
public struct Tracked: Sendable, Equatable {
    public var id: String
    /// Where it is or, while hidden, where it has probably got to.
    public var center: Point
    /// Which of this frame's sightings it is; nil while hidden.
    public var sighting: Int?

    public init(id: String, center: Point, sighting: Int?) {
        self.id = id
        self.center = center
        self.sighting = sighting
    }
}

/// Gives sightings lasting IDs, even as people pass in front of one another.
///
/// Each thing is expected where its speed would have taken it, and the sightings are
/// shared out so as to fit best overall, by distance and by look. Something hidden is
/// kept for `hold` seconds, or for up to `behind` while something else is in front of
/// where it should be. IDs are never reused.
public struct Tracker: Sendable {
    /// How long something not seen is kept, in seconds.
    public var hold: Double
    /// How long something is kept while something else hides it, in seconds.
    public var behind: Double

    /// Sightings in a row that it takes to get an ID, so that a mistake in one frame
    /// doesn't make one.
    public static let sightingsNeeded = 3

    private struct Track {
        var id: String?
        var center: Point
        var velocity = Point(0, 0)
        var size: Double
        var look: [Double]?
        var sightings = 1
        var seen: Double
        /// When it was last seen, or last had something in front of it.
        var accounted: Double
        /// Tells tracks apart, even those with no ID yet.
        var number: Int
        /// The track in front of it, if it's hidden behind one.
        var cover: Int?
        /// Where it's expected now.
        var expected: Point
    }

    private let prefix: String
    private var tracks: [Track] = []
    private var made = 0
    private var started = 0
    private var last: Double?
    /// Frames in a row that two tracks, by number, have each looked like the other.
    private var mixedUp: [[Int]: Int] = [:]

    public init(prefix: String, hold: Double = 0.5, behind: Double = 3) {
        self.prefix = prefix
        self.hold = hold
        self.behind = behind
    }

    /// Forgets everything. IDs still aren't reused.
    public mutating func clear() {
        tracks = []
        last = nil
        mixedUp = [:]
    }

    /// Takes in everything seen at `time`, in seconds, and returns everything that
    /// exists now, oldest first.
    public mutating func update(_ sightings: [Sighting], at time: Double) -> [Tracked] {
        // A clock that jumps back would make nonsense of the speeds.
        if let last, time < last { for i in tracks.indices { tracks[i].seen = time; tracks[i].accounted = time } }
        last = time

        for i in tracks.indices { tracks[i].expected = expected(tracks[i], at: time) }
        for i in tracks.indices { stayBehindCover(i) }
        let costs = tracks.map { track in sightings.map { cost(track, $0, at: time) } }
        let pairs = cheapestPairs(costs).enumerated().map { row, column in
            column.flatMap { costs[row][$0] < forbidden ? $0 : nil }
        }

        var sightingFor: [Int?] = pairs
        for (i, pair) in pairs.enumerated() {
            if let pair { see(&tracks[i], sightings[pair], at: time) }
        }
        undoSwaps(pairs.map { pair in pair.flatMap { sightings[$0].look } })
        // Hidden, with something in front: that's why it's not seen.
        let visible = zip(tracks, pairs).filter { $0.1 != nil }.map(\.0)
        for i in tracks.indices where pairs[i] == nil {
            let track = tracks[i]
            let cover = visible.filter { $0.center.distance(to: track.expected) < 1.5 * max($0.size, track.size) }
                .min { $0.center.distance(to: track.expected) < $1.center.distance(to: track.expected) }
            if let cover {
                tracks[i].accounted = time
                tracks[i].cover = cover.number
                stayBehindCover(i)
            }
        }
        for i in tracks.indices.reversed() where pairs[i] == nil {
            let track = tracks[i]
            let gone = track.id == nil || time - track.accounted > hold || time - track.seen > max(hold, behind)
            if gone { tracks.remove(at: i); sightingFor.remove(at: i) }
        }

        let used = Set(pairs.compactMap { $0 })
        for (i, sighting) in sightings.enumerated() where !used.contains(i) {
            started += 1
            tracks.append(Track(
                center: sighting.center, size: sighting.size ?? Self.usualSize, look: sighting.look,
                seen: time, accounted: time, number: started, expected: sighting.center
            ))
            sightingFor.append(i)
        }

        var result: [Tracked] = []
        for i in tracks.indices {
            if tracks[i].id == nil, tracks[i].sightings >= Self.sightingsNeeded {
                made += 1
                tracks[i].id = "\(prefix)\(made)"
            }
            guard let id = tracks[i].id else { continue }
            let center = sightingFor[i] == nil ? tracks[i].expected : tracks[i].center
            result.append(Tracked(id: id, center: center, sighting: sightingFor[i]))
        }
        return result
    }

    // MARK: Matching

    /// A size for things whose size isn't known.
    private static let usualSize = 0.08

    private let forbidden = 1e6

    /// Longer than this unseen, in seconds, and it's hidden rather than just missed.
    private let lapse = 0.12

    /// Where its speed would have taken it, slowing to a stop: the longer something is
    /// hidden, the less its old speed says.
    private func expected(_ track: Track, at time: Double) -> Point {
        let hidden = max(time - track.seen, 0)
        let travel = 0.6 * (1 - exp(-hidden / 0.6))
        return Point(
            min(max(track.center.x + track.velocity.x * travel, 0), 1),
            min(max(track.center.y + track.velocity.y * travel, 0), 1)
        )
    }

    /// Something hidden behind another that moves must be moving too, or it would have
    /// been seen: so expect it no farther out than the other hides.
    private mutating func stayBehindCover(_ i: Int) {
        guard let number = tracks[i].cover, let cover = tracks.first(where: { $0.number == number }) else { return }
        let expected = tracks[i].expected, center = cover.expected
        let most = 0.9 * max(cover.size, tracks[i].size)
        let distance = expected.distance(to: center)
        guard distance > most else { return }
        tracks[i].expected = Point(
            center.x + (expected.x - center.x) * most / distance, center.y + (expected.y - center.y) * most / distance
        )
    }

    /// How badly a sighting fits: 0 is perfectly.
    private func cost(_ track: Track, _ sighting: Sighting, at time: Double) -> Double {
        let hidden = max(time - track.seen, 0)
        // How far off it could be, growing with the time since it was seen.
        let reach = min(1 + 8 * hidden, 4) * track.size
        let distance = sighting.center.distance(to: track.expected)
        guard distance <= reach else { return forbidden }
        // Squared, since plain distances can't tell a crossing from no crossing: along
        // a line, both ways of pairing can add up to the same.
        var far = (distance / reach) * (distance / reach)
        // Whoever is hidden shouldn't take the sighting of the one in front.
        if hidden > lapse { far += 0.15 }
        guard let a = track.look, let b = sighting.look else { return far + 0.3 }
        let unlike = difference(a, b)
        // Someone else, near where a hidden person should be.
        if hidden > 0.2, unlike > 0.6 { return forbidden }
        return far + unlike
    }

    /// Two people who come out from behind a third can be taken for each other. If each
    /// then looks like the other did, for a few frames, gives them their own IDs back.
    /// `looks` has each track's look in this frame, where it could be told.
    private mutating func undoSwaps(_ looks: [[Double]?]) {
        var still: [[Int]: Int] = [:]
        for i in tracks.indices {
            for j in tracks.indices where j > i {
                guard let a = tracks[i].look, let b = tracks[j].look, let nowA = looks[i], let nowB = looks[j]
                else { continue }
                let asIs = difference(a, nowA) + difference(b, nowB)
                let swapped = difference(a, nowB) + difference(b, nowA)
                guard asIs - swapped > 0.6 else { continue }
                let pair = [tracks[i].number, tracks[j].number]
                let count = mixedUp[pair, default: 0] + 1
                guard count >= 5 else { still[pair] = count; continue }
                (tracks[i].id, tracks[j].id) = (tracks[j].id, tracks[i].id)
                (tracks[i].look, tracks[j].look) = (b, a)
            }
        }
        mixedUp = still
    }

    private func see(_ track: inout Track, _ sighting: Sighting, at time: Double) {
        let elapsed = time - track.seen
        track.sightings += 1
        if elapsed > 0 {
            // Smoothed, since a wobble between two frames looks like a high speed.
            let weight = max(0.15, 1 / Double(track.sightings))
            let x = (sighting.center.x - track.center.x) / elapsed
            let y = (sighting.center.y - track.center.y) / elapsed
            track.velocity.x += weight * (x - track.velocity.x)
            track.velocity.y += weight * (y - track.velocity.y)
        }
        track.center = sighting.center
        track.expected = sighting.center
        if let size = sighting.size { track.size += 0.3 * (size - track.size) }
        if let look = sighting.look {
            // Barely, if it's suddenly quite different: this may be someone else.
            let weight = track.look.map { difference($0, look) > 0.5 ? 0.02 : 0.1 } ?? 1
            track.look = zip(track.look ?? look, look).map { $0 + weight * ($1 - $0) }
        }
        track.seen = time
        track.accounted = time
        track.cover = nil
    }
}

/// How unlike two looks are, from 0 (the same) to 1 (nothing in common): the
/// Hellinger distance.
func difference(_ a: [Double], _ b: [Double]) -> Double {
    let shared = zip(a, b).map { ($0 * $1).squareRoot() }.reduce(0, +)
    return max(0, 1 - shared).squareRoot()
}
