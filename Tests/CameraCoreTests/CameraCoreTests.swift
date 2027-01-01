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
        #expect(combineHeads(faces: [face], bodies: [Sighting(center: Point(0.51, 0.27))]) == [Sighting(center: face.head, size: 0.1)])
    }

    @Test func aHeadWithNoFaceIsKept() {
        let face = Face(center: Point(0.5, 0.3), height: 0.1)
        let other = Sighting(center: Point(0.7, 0.28))
        #expect(combineHeads(faces: [face], bodies: [other]) == [Sighting(center: face.head, size: 0.1), other])
        #expect(combineHeads(faces: [], bodies: [other]) == [other])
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

@Suite struct ClothingTests {
    @Test func boxesAreBelowHeadsThatStandApart() throws {
        let heads = [0.2, 0.6, 0.68].map { Sighting(center: Point($0, 0.1), size: 0.08) }
        let boxes = clothingBoxes(below: heads, width: 1, height: 0.5625)
        #expect(boxes.map { $0 == nil } == [false, true, true])
        let box = try #require(boxes[0])
        #expect(box.top > 0.1 + 0.08 && box.left < 0.2 && box.right > 0.2)
    }

    @Test func tooLowOrNoSizeHasNone() {
        let heads = [Sighting(center: Point(0.2, 0.5), size: 0.08), Sighting(center: Point(0.7, 0.1))]
        #expect(clothingBoxes(below: heads, width: 1, height: 0.5625) == [nil, nil])
    }

    @Test func colorsAreToldApartAndShadesAreNot() {
        func cloth(_ r: Double, _ g: Double, _ b: Double) -> [Double] { colorShares(Array(repeating: (r, g, b), count: 100)) }
        let teal = cloth(0, 0.5, 0.6)
        #expect(abs(teal.reduce(0, +) - 1) < 1e-9)
        #expect(difference(teal, cloth(0, 0.3, 0.37)) < 0.3)
        #expect(difference(teal, cloth(0.7, 0.1, 0.1)) > 0.7)
        #expect(difference(teal, cloth(0.05, 0.05, 0.05)) > 0.7)
        #expect(difference(cloth(0.9, 0.9, 0.9), cloth(0.1, 0.1, 0.1)) > 0.7)
    }
}
