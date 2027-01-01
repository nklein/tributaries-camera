/// Gives detections lasting IDs by matching each to the nearest thing seen just
/// before. A stand-in for a real tracker: it predicts no motion and compares no
/// appearance, so people who cross can swap IDs.
public struct NearestTracker: Sendable {
    /// How long something stays where it was last seen after it's no longer
    /// detected, in seconds, before its ID is gone.
    public var hold: Double

    private struct Track {
        var position: Point
        var seen: Double
    }

    private let prefix: String
    private var tracks: [String: Track] = [:]
    private var made = 0

    public init(prefix: String, hold: Double = 0.5) {
        self.prefix = prefix
        self.hold = hold
    }

    public var positions: [String: Point] { tracks.mapValues(\.position) }

    /// Forgets everything. IDs still aren't reused.
    public mutating func clear() { tracks = [:] }

    /// Takes in every detection at `time`, in seconds, and returns every ID that
    /// exists now.
    public mutating func update(_ detections: [Point], at time: Double) -> [String: Point] {
        tracks = tracks.filter { time - $0.value.seen <= hold }

        // Closest pairs first, each track and detection used once.
        var pairs: [(distance: Double, id: String, index: Int)] = []
        for (id, track) in tracks {
            for (index, point) in detections.enumerated() {
                let distance = point.distance(to: track.position)
                if distance <= reach(after: time - track.seen) { pairs.append((distance, id, index)) }
            }
        }
        pairs.sort { ($0.distance, $0.id, $0.index) < ($1.distance, $1.id, $1.index) }
        var usedIDs: Set<String> = []
        var usedDetections: Set<Int> = []
        for pair in pairs where !usedIDs.contains(pair.id) && !usedDetections.contains(pair.index) {
            usedIDs.insert(pair.id)
            usedDetections.insert(pair.index)
            tracks[pair.id] = Track(position: detections[pair.index], seen: time)
        }

        for (index, point) in detections.enumerated() where !usedDetections.contains(index) {
            made += 1
            tracks["\(prefix)\(made)"] = Track(position: point, seen: time)
        }
        return positions
    }

    /// How far something could have moved, in units of the image's longer side.
    private func reach(after seconds: Double) -> Double {
        min(0.05 + 0.8 * max(seconds, 0), 0.25)
    }
}
