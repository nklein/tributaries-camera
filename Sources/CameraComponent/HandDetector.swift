import CameraCore
import CoreVideo
import Vision

/// Finds hands and their fingertips in a picture, with Vision's hand pose detection.
struct HandDetector {
    private typealias Joint = VNHumanHandPoseObservation.JointName
    private static let tips: [(Joint, Finger)] = [
        (.thumbTip, .thumb), (.indexTip, .index), (.middleTip, .middle), (.ringTip, .ring), (.littleTip, .little),
    ]
    private static let knuckles: [(Joint, Finger)] = [
        (.indexMCP, .index), (.middleMCP, .middle), (.ringMCP, .ring), (.littleMCP, .little),
    ]

    /// Takes longer the more hands there are, so call it on a queue of its own.
    func hands(
        in image: CVPixelBuffer, geometry: FrameGeometry, minConfidence: Double, most: Int
    ) throws -> [Hand] {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = most
        try VNImageRequestHandler(cvPixelBuffer: image, orientation: .up).perform([request])
        return withoutRepeats((request.results ?? []).compactMap { hand in
            func point(_ joint: Joint) -> Point? {
                guard let point = try? hand.recognizedPoint(joint), Double(point.confidence) >= minConfidence
                else { return nil }
                return geometry.unit(fromVision: point.location.x, point.location.y)
            }
            func points(_ joints: [(Joint, Finger)]) -> [Finger: Point] {
                Dictionary(uniqueKeysWithValues: joints.compactMap { joint, finger in point(joint).map { (finger, $0) } })
            }
            let left: Bool? = switch hand.chirality {
            case .left: true
            case .right: false
            default: nil
            }
            return Hand(wrist: point(.wrist), knuckles: points(Self.knuckles), tips: points(Self.tips), left: left)
        })
    }
}
