import Foundation
import Testing

@testable import CameraCore

/// The same numbers every time.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private let red = [0.8, 0.1, 0.1], blue = [0.1, 0.1, 0.8]
private let size = 0.08

/// Runs made-up people past a tracker at 20 frames a second. `paths` says where each
/// one is at a time; the first is nearest the camera, and hides any other whose head
/// is within `hides` of theirs. Returns each person's ID whenever they were seen.
private func run(
    seconds: Double, looks: [[Double]?], seed: UInt64, hides: Double = 0.07, missed: Double = 0.05,
    paths: [(Double) -> Point]
) -> [[String]] {
    var dice = Dice(state: seed)
    var tracker = Tracker(prefix: "h")
    var ids = [[String]](repeating: [], count: paths.count)
    for frame in 0..<Int(seconds * 20) {
        let time = Double(frame) / 20
        let places = paths.map { $0(time) }
        var seen: [(person: Int, sighting: Sighting)] = []
        for (person, place) in places.enumerated() {
            let hidden = places[..<person].contains { $0.distance(to: place) < hides }
            if hidden || Double.random(in: 0..<1, using: &dice) < missed { continue }
            // Clothing can't be told apart while two people overlap.
            let overlapped = places.enumerated().contains { $0.offset != person && abs($0.element.x - place.x) < 2 * size }
            let wobbled = Point(
                place.x + Double.random(in: -0.004...0.004, using: &dice),
                place.y + Double.random(in: -0.004...0.004, using: &dice)
            )
            seen.append((person, Sighting(center: wobbled, size: size, look: overlapped ? nil : looks[person])))
        }
        seen.shuffle(using: &dice)
        for tracked in tracker.update(seen.map(\.sighting), at: time) {
            if let i = tracked.sighting { ids[seen[i].person].append(tracked.id) }
        }
    }
    return ids
}

/// Whether everyone had one ID all along, and not each other's.
private func kept(_ ids: [[String]]) -> Bool {
    ids.allSatisfy { Set($0).count == 1 } && Set(ids.compactMap(\.first)).count == ids.count
}

@Suite struct TrackerTests {
    @Test(arguments: [0.15, 0.3, 0.6])
    func peopleWhoCrossKeepTheirIDs(speed: Double) {
        let results = (0..<50).map { seed in
            run(seconds: 0.8 / speed, looks: [nil, nil], seed: seed, paths: [
                { Point(0.1 + speed * $0, 0.30) }, { Point(0.9 - speed * $0, 0.28) },
            ])
        }
        #expect(results.filter(kept).count >= 48)
    }

    /// They meet, one goes behind the other, and both go back the way they came. Only
    /// their clothes say that they didn't cross.
    @Test func clothesTellWhoTurnedBack() {
        func there(_ t: Double) -> Double { t < 2 ? t : t < 2.6 ? 2 : 4.6 - t }
        let results = (0..<50).map { seed in
            run(seconds: 4.6, looks: [red, blue], seed: seed, paths: [
                { Point(0.2 + 0.14 * there($0), 0.30) }, { Point(0.8 - 0.14 * there($0), 0.28) },
            ])
        }
        #expect(results.filter(kept).count >= 48)
    }

    /// All three pile up, with two hidden behind one for up to 2.65 seconds. Who came out
    /// where is anyone's guess until their clothes show, so only the end counts.
    @Test func threePeopleWhoPileUpAreSortedOutByTheirClothes() {
        let results = (0..<50).map { seed in
            run(seconds: 12, looks: [red, blue, [0.1, 0.8, 0.1]], seed: seed, paths: [
                { Point(0.5 + 0.35 * sin(0.9 * $0), 0.32) }, { Point(0.5 + 0.35 * sin(0.6 * $0 + 2), 0.28) },
                { Point(0.5 + 0.35 * sin(1.2 * $0 + 4), 0.25) },
            ])
        }
        #expect(results.filter { $0.allSatisfy { $0.first == $0.last } }.count >= 45)
    }

    @Test func someoneBehindAnotherIsKeptAndThenFound() {
        var tracker = Tracker(prefix: "h", hold: 0.5, behind: 3)
        let front = Sighting(center: Point(0.5, 0.3), size: size), back = Sighting(center: Point(0.56, 0.28), size: size)
        for i in 0..<20 { _ = tracker.update([front, back], at: Double(i) * 0.05) }
        var last: [Tracked] = []
        for i in 20..<60 { last = tracker.update([front], at: Double(i) * 0.05) }  // two seconds
        #expect(last.map(\.id) == ["h1", "h2"])
        #expect(last.map(\.sighting) == [0, nil])
        #expect(tracker.update([back, front], at: 3).map(\.id) == ["h1", "h2"])
        // Not forever, though.
        for i in 61..<130 { last = tracker.update([front], at: Double(i) * 0.05) }
        #expect(last.map(\.id) == ["h1"])
    }

    @Test func someoneWhoLeavesIsGoneAfterTheHold() {
        var tracker = Tracker(prefix: "h", hold: 0.5)
        let someone = Sighting(center: Point(0.5, 0.3), size: size)
        for i in 0..<10 { _ = tracker.update([someone], at: Double(i) * 0.05) }
        #expect(tracker.update([], at: 0.9).map(\.id) == ["h1"])
        #expect(tracker.update([], at: 1.0).isEmpty)
        for i in 0..<3 { _ = tracker.update([someone], at: 1.1 + Double(i) * 0.05) }
        #expect(tracker.update([someone], at: 1.3).map(\.id) == ["h2"])  // never h1 again
    }

    @Test func aMistakeInOneFrameGetsNoID() {
        var tracker = Tracker(prefix: "h")
        #expect(tracker.update([Sighting(center: Point(0.5, 0.3))], at: 0).isEmpty)
        #expect(tracker.update([], at: 0.05).isEmpty)
        for i in 2..<5 { _ = tracker.update([Sighting(center: Point(0.2, 0.3))], at: Double(i) * 0.05) }
        #expect(tracker.update([Sighting(center: Point(0.2, 0.3))], at: 0.25).map(\.id) == ["h1"])
    }

    @Test func clearingDoesNotReuseIDs() {
        var tracker = Tracker(prefix: "h")
        let someone = [Sighting(center: Point(0.5, 0.3))]
        for i in 0..<3 { _ = tracker.update(someone, at: Double(i) * 0.05) }
        tracker.clear()
        #expect(tracker.update(someone, at: 0.15).isEmpty)
        for i in 4..<6 { _ = tracker.update(someone, at: Double(i) * 0.05) }
        #expect(tracker.update(someone, at: 0.3).map(\.id) == ["h2"])
    }
}

@Suite struct AssignmentTests {
    @Test func matchesTryingEveryOrder() {
        var dice = Dice(state: 7)
        func cheapest(_ costs: [[Double]], _ row: Int = 0, _ used: Set<Int> = []) -> Double {
            guard row < costs.count else { return 0 }
            return costs[row].indices.filter { !used.contains($0) }
                .map { costs[row][$0] + cheapest(costs, row + 1, used.union([$0])) }.min()!
        }
        for _ in 0..<200 {
            let rows = Int.random(in: 1...4, using: &dice), columns = Int.random(in: rows...5, using: &dice)
            let costs = (0..<rows).map { _ in (0..<columns).map { _ in Double.random(in: 0...1, using: &dice) } }
            let pairs = cheapestPairs(costs).map { $0! }
            #expect(Set(pairs).count == rows)
            #expect(abs(zip(costs, pairs).map { $0[$1] }.reduce(0, +) - cheapest(costs)) < 1e-9)
            // On its side, the same pairs.
            let turned = cheapestPairs((0..<columns).map { c in costs.map { $0[c] } })
            #expect(turned.enumerated().allSatisfy { c, r in r.map { pairs[$0] == c } ?? !pairs.contains(c) })
        }
    }

    @Test func nothingToPair() {
        #expect(cheapestPairs([]) == [])
        #expect(cheapestPairs([[], []]) == [nil, nil])
    }
}
