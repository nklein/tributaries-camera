import CameraCore
import CoreVideo
import Vision

/// Finds the center of each head in a picture, with two of Vision's detectors. Face
/// detection works close up, far away, and in a crowd, but needs to see the face.
/// Body pose also finds heads turned away, but needs to see about waist up.
struct HeadDetector {
    private static let joints: [(VNHumanBodyPoseObservation.JointName, HeadJoint)] = [
        (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye),
        (.leftEar, .leftEar), (.rightEar, .rightEar),
    ]

    /// Takes tens of milliseconds, so call it on a queue of its own.
    func heads(in image: CVPixelBuffer, geometry: FrameGeometry, minConfidence: Double) throws -> [Point] {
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
            return headCenter(found)
        }
        return combineHeads(faces: faces, bodies: bodies)
    }
}
