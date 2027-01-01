import CameraCore
import CoreVideo
import Vision

/// Finds the center of each head in a picture, with Vision's body pose detection.
struct HeadDetector {
    private static let joints: [(VNHumanBodyPoseObservation.JointName, HeadJoint)] = [
        (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye),
        (.leftEar, .leftEar), (.rightEar, .rightEar),
    ]

    /// Takes tens of milliseconds, so call it on a queue of its own.
    func heads(in image: CVPixelBuffer, geometry: FrameGeometry, minConfidence: Double) throws -> [Point] {
        let request = VNDetectHumanBodyPoseRequest()
        try VNImageRequestHandler(cvPixelBuffer: image, orientation: .up).perform([request])
        return (request.results ?? []).compactMap { body in
            var found: [HeadJoint: Point] = [:]
            for (name, joint) in Self.joints {
                guard let point = try? body.recognizedPoint(name), Double(point.confidence) >= minConfidence
                else { continue }
                found[joint] = geometry.unit(fromVision: point.location.x, point.location.y)
            }
            return headCenter(found)
        }
    }
}
