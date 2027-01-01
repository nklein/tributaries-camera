import CameraCore
import CoreVideo
import Vision

/// Finds each head in a picture, and the colors of the clothes below it, with two of Vision's detectors. Face
/// detection works close up, far away, and in a crowd, but needs to see the face.
/// Body pose also finds heads turned away, but needs to see about waist up.
struct HeadDetector {
    private static let joints: [(VNHumanBodyPoseObservation.JointName, HeadJoint)] = [
        (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye),
        (.leftEar, .leftEar), (.rightEar, .rightEar),
    ]

    /// Takes tens of milliseconds, so call it on a queue of its own.
    func heads(in image: CVPixelBuffer, geometry: FrameGeometry, minConfidence: Double) throws -> [Sighting] {
        let faceRequest = VNDetectFaceRectanglesRequest()
        let bodyRequest = VNDetectHumanBodyPoseRequest()
        try VNImageRequestHandler(cvPixelBuffer: image, orientation: .up).perform([faceRequest, bodyRequest])

        let faces = (faceRequest.results ?? []).filter { Double($0.confidence) >= minConfidence }.map { face in
            let box = face.boundingBox
            let top = geometry.unit(fromVision: box.midX, box.maxY)
            let bottom = geometry.unit(fromVision: box.midX, box.minY)
            return Face(center: Point(top.x, (top.y + bottom.y) / 2), height: bottom.y - top.y)
        }
        let bodies = (bodyRequest.results ?? []).compactMap { body in
            var found: [HeadJoint: Point] = [:]
            for (name, joint) in Self.joints {
                guard let point = try? body.recognizedPoint(name), Double(point.confidence) >= minConfidence
                else { continue }
                found[joint] = geometry.unit(fromVision: point.location.x, point.location.y)
            }
            guard let center = headCenter(found) else { return Sighting?.none }
            var shoulders: [Point] = []
            for name in [VNHumanBodyPoseObservation.JointName.leftShoulder, .rightShoulder] {
                guard let point = try? body.recognizedPoint(name), Double(point.confidence) >= minConfidence
                else { continue }
                shoulders.append(geometry.unit(fromVision: point.location.x, point.location.y))
            }
            return Sighting(center: center, size: faceHeight(
                ears: found[.leftEar].flatMap { left in found[.rightEar].map { left.distance(to: $0) } },
                shoulders: shoulders.count == 2 ? shoulders[0].distance(to: shoulders[1]) : nil
            ))
        }
        var heads = combineHeads(faces: faces, bodies: bodies)
        let corner = geometry.unit(fromVision: geometry.mirrored ? 0 : 1, 0)
        for (i, box) in clothingBoxes(below: heads, width: corner.x, height: corner.y).enumerated() {
            guard let box else { continue }
            heads[i].look = colorShares(colors(in: box, of: image, geometry: geometry))
        }
        return heads
    }
}
