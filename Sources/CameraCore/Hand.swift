public enum Finger: String, Sendable, Hashable, CaseIterable {
    case thumb, index, middle, ring, little
}

/// A hand found in one frame.
public struct Hand: Sendable, Equatable {
    /// The middle of the palm, and the hand's length.
    public var palm: Sighting
    /// The fingertips that could be seen.
    public var tips: [Finger: Point]

    public init(palm: Sighting, tips: [Finger: Point]) {
        self.palm = palm
        self.tips = tips
    }

    /// From the wrist and the knuckles, by finger, that were found. Nil if there are too
    /// few to say where the palm is. `left` is whether it looks like a left hand.
    public init?(wrist: Point?, knuckles: [Finger: Point], tips: [Finger: Point], left: Bool?) {
        let joints = [wrist].compactMap { $0 } + knuckles.filter { $0.key != .thumb }.map(\.value)
        guard joints.count >= 3 else { return nil }
        let n = Double(joints.count)
        let center = Point(joints.map(\.x).reduce(0, +) / n, joints.map(\.y).reduce(0, +) / n)
        // The palm is about half of the hand. Pointed at the camera it looks short, but
        // no narrower, so take whichever makes it longer.
        var lengths: [Double] = []
        if let wrist, let middle = knuckles[.middle] { lengths.append(2 * wrist.distance(to: middle)) }
        if let index = knuckles[.index], let little = knuckles[.little] { lengths.append(2.4 * index.distance(to: little)) }
        // Only a hint: which hand it is gets mistaken often, so this is too weak to
        // rule anything out.
        let look = left.map { $0 ? [0.7, 0.3] : [0.3, 0.7] }
        self.init(palm: Sighting(center: center, size: lengths.max(), look: look), tips: tips)
    }
}

/// Leaves out a hand found a second time in the same place.
public func withoutRepeats(_ hands: [Hand]) -> [Hand] {
    hands.reduce(into: []) { kept, hand in
        let repeated = kept.contains {
            $0.palm.center.distance(to: hand.palm.center) < 0.25 * min($0.palm.size ?? 0.05, hand.palm.size ?? 0.05)
        }
        if !repeated { kept.append(hand) }
    }
}

/// Gives fingertips lasting IDs: their hand's ID and the finger's name, such as
/// `hand1-index`. One that's hidden stays in the same place on its hand for a while.
public struct FingertipTracker: Sendable {
    /// How long a fingertip that isn't seen is kept, in seconds, if its hand is.
    public var hold: Double

    private struct Tip {
        /// From the middle of the palm.
        var offset: Point
        var seen: Double
    }

    private var tips: [String: [Finger: Tip]] = [:]

    public init(hold: Double = 0.5) { self.hold = hold }

    public mutating func clear() { tips = [:] }

    /// `tracked` is what a `Tracker` made of the palms of `hands`, in the same order.
    public mutating func update(_ tracked: [Tracked], _ hands: [Hand], at time: Double) -> [Tracked] {
        var kept: [String: [Finger: Tip]] = [:]
        var result: [Tracked] = []
        for hand in tracked {
            var mine = tips[hand.id] ?? [:]
            if let i = hand.sighting {
                mine = mine.filter { time - $0.value.seen <= hold }
                for (finger, point) in hands[i].tips {
                    mine[finger] = Tip(offset: Point(point.x - hand.center.x, point.y - hand.center.y), seen: time)
                }
            }
            for finger in Finger.allCases {
                guard let tip = mine[finger] else { continue }
                result.append(Tracked(
                    id: "\(hand.id)-\(finger.rawValue)",
                    center: Point(hand.center.x + tip.offset.x, hand.center.y + tip.offset.y),
                    sighting: tip.seen == time ? hand.sighting : nil
                ))
            }
            kept[hand.id] = mine
        }
        tips = kept
        return result
    }
}
