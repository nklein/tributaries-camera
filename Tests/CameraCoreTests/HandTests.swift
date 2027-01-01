import Testing

@testable import CameraCore

/// A hand with its palm's middle at (x, 0.3), and these fingers showing.
private func hand(_ x: Double, _ fingers: [Finger] = Finger.allCases) -> Hand {
    var tips: [Finger: Point] = [:]
    for (i, finger) in Finger.allCases.enumerated() where fingers.contains(finger) {
        tips[finger] = Point(x + 0.01 * Double(i), 0.2)
    }
    return Hand(palm: Sighting(center: Point(x, 0.3), size: 0.1), tips: tips)
}

@Suite struct HandTests {
    @Test func thePalmIsBetweenTheWristAndTheKnuckles() throws {
        let knuckles: [Finger: Point] = [.index: Point(0.48, 0.3), .middle: Point(0.5, 0.3), .little: Point(0.52, 0.3)]
        let hand = try #require(Hand(wrist: Point(0.5, 0.4), knuckles: knuckles, tips: [:], left: true))
        #expect(hand.palm.center.distance(to: Point(0.5, 0.325)) < 1e-9)
        #expect(abs(hand.palm.size! - 0.2) < 1e-9)
        #expect(Hand(wrist: Point(0.5, 0.4), knuckles: [.index: Point(0.48, 0.3)], tips: [:], left: nil) == nil)
    }

    @Test func aHandFoundTwiceCountsOnce() {
        #expect(withoutRepeats([hand(0.5), hand(0.51), hand(0.56)]).map(\.palm.center.x) == [0.5, 0.56])
    }

    /// Both hands pass at one height, looking alike but for which hand each is.
    @Test func handsThatCrossKeepTheirFingertips() {
        var palms = Tracker(prefix: "hand"), tips = FingertipTracker()
        var last: [Tracked] = []
        for i in 0..<60 {
            let t = Double(i) / 30
            var hands = [hand(0.2 + 0.3 * t), hand(0.8 - 0.3 * t)]
            hands[0].palm.look = [0.7, 0.3]
            hands[1].palm.look = [0.3, 0.7]
            last = tips.update(palms.update(hands.map(\.palm), at: t), hands, at: t)
        }
        #expect(Set(last.map(\.id)) == Set(Finger.allCases.flatMap { ["hand1-\($0.rawValue)", "hand2-\($0.rawValue)"] }))
        #expect(last.first { $0.id == "hand1-thumb" }!.center.x > 0.7)
        #expect(last.first { $0.id == "hand2-thumb" }!.center.x < 0.3)
    }

    @Test func aHiddenFingertipMovesWithItsHandAndThenGoes() {
        var palms = Tracker(prefix: "hand"), tips = FingertipTracker(hold: 0.3)
        func step(_ hands: [Hand], _ time: Double) -> [Tracked] {
            tips.update(palms.update(hands.map(\.palm), at: time), hands, at: time)
        }
        for i in 0..<4 { _ = step([hand(0.5)], Double(i) * 0.1) }
        let hidden = step([hand(0.52, [.index])], 0.4)
        #expect(hidden.count == 5)
        let thumb = hidden.first { $0.id == "hand1-thumb" }
        #expect(thumb?.sighting == nil && abs(thumb!.center.x - 0.52) < 1e-9)
        #expect(step([hand(0.52, [.index])], 0.7).map(\.id) == ["hand1-index"])
    }
}
