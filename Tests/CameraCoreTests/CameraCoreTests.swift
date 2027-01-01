import Testing

@testable import CameraCore

private func close(_ a: Point?, _ b: Point) -> Bool { a.map { $0.distance(to: b) < 1e-9 } ?? false }

@Suite struct GeometryTests {
    @Test func theOriginIsAtTheTopLeftAndTheLongerSideSpansOne() {
        let wide = FrameGeometry(width: 1280, height: 720)
        #expect(close(wide.unit(fromVision: 0, 1), Point(0, 0)))
        #expect(close(wide.unit(fromVision: 1, 0), Point(1, 0.5625)))
        let tall = FrameGeometry(width: 720, height: 1280)
        #expect(close(tall.unit(fromVision: 1, 0), Point(0.5625, 1)))
    }

    @Test func mirroringFlipsOnlyLeftAndRight() {
        let tall = FrameGeometry(width: 720, height: 1280, mirrored: true)
        #expect(close(tall.unit(fromVision: 0, 0.75), Point(0.5625, 0.25)))
    }
}

@Suite struct HeadTests {
    @Test func bothEarsBeatTheRest() {
        #expect(close(headCenter([.leftEar: Point(0.4, 0.2), .rightEar: Point(0.6, 0.4), .nose: Point(0.9, 0.9)]), Point(0.5, 0.3)))
    }

    @Test func otherwiseItIsTheMean() {
        #expect(close(headCenter([.leftEar: Point(0.2, 0.2), .nose: Point(0.4, 0.4)]), Point(0.3, 0.3)))
        #expect(headCenter([:]) == nil)
        #expect(headCenter([.leftEye: Point(0.2, 0.2)]) == nil)
    }

    @Test func aHeadFoundBothWaysCountsOnce() {
        let face = Face(center: Point(0.5, 0.3), height: 0.1)
        #expect(close(face.head, Point(0.5, 0.28)))
        #expect(combineHeads(faces: [face], bodies: [Point(0.51, 0.27)]) == [face.head])
    }

    @Test func aHeadWithNoFaceIsKept() {
        let face = Face(center: Point(0.5, 0.3), height: 0.1)
        #expect(combineHeads(faces: [face], bodies: [Point(0.7, 0.28)]) == [face.head, Point(0.7, 0.28)])
        #expect(combineHeads(faces: [], bodies: [Point(0.7, 0.28)]) == [Point(0.7, 0.28)])
    }
}

@Suite struct NearestTrackerTests {
    @Test func idsFollowWhoeverMovesALittle() {
        var tracker = NearestTracker(prefix: "h")
        let first = tracker.update([Point(0.2, 0.2), Point(0.8, 0.2)], at: 0)
        #expect(Set(first.keys) == ["h1", "h2"])
        // Listed the other way around, as Vision may.
        let next = tracker.update([Point(0.78, 0.2), Point(0.22, 0.2)], at: 0.033)
        #expect(next == ["h1": Point(0.22, 0.2), "h2": Point(0.78, 0.2)])
    }

    @Test func aHiddenHeadIsHeldAndThenGone() {
        var tracker = NearestTracker(prefix: "h", hold: 0.5)
        _ = tracker.update([Point(0.5, 0.2)], at: 0)
        #expect(tracker.update([], at: 0.4) == ["h1": Point(0.5, 0.2)])
        #expect(tracker.update([Point(0.52, 0.2)], at: 0.45) == ["h1": Point(0.52, 0.2)])
        #expect(tracker.update([], at: 1).isEmpty)
        // Back too late: a new ID.
        #expect(tracker.update([Point(0.52, 0.2)], at: 1.1).keys.sorted() == ["h2"])
    }

    @Test func someoneFarAwayIsSomeoneElse() {
        var tracker = NearestTracker(prefix: "h")
        _ = tracker.update([Point(0.1, 0.2)], at: 0)
        #expect(tracker.update([Point(0.9, 0.2)], at: 0.033)["h2"] == Point(0.9, 0.2))
    }

    @Test func clearingDoesNotReuseIDs() {
        var tracker = NearestTracker(prefix: "h")
        _ = tracker.update([Point(0.1, 0.2)], at: 0)
        tracker.clear()
        #expect(tracker.update([Point(0.1, 0.2)], at: 0.03).keys.sorted() == ["h2"])
    }
}

@Suite struct CameraChoiceTests {
    private let cameras = [
        CameraInfo(id: "A", name: "FaceTime HD Camera"), CameraInfo(id: "B", name: "USB"), CameraInfo(id: "C", name: "USB"),
    ]

    @Test func byNameOrID() throws {
        #expect(try chooseCamera("facetime hd camera", from: cameras).id == "A")
        #expect(try chooseCamera("C", from: cameras).id == "C")
    }

    @Test func aWrongNameListsTheCameras() {
        let error = #expect(throws: CameraChoiceError.self) { try chooseCamera("webcam", from: cameras) }
        #expect(error?.description.contains("FaceTime HD Camera") == true)
    }

    @Test func aSharedNameNeedsAnID() {
        let error = #expect(throws: CameraChoiceError.self) { try chooseCamera("USB", from: cameras) }
        #expect(error?.description.contains("(B)") == true && error?.description.contains("(C)") == true)
    }
}
