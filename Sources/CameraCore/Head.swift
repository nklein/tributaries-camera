/// The joints that say where a head is.
public enum HeadJoint: Sendable, Hashable, CaseIterable {
    case nose, leftEye, rightEye, leftEar, rightEar
}

/// The center of a head, from whichever of its joints were found: midway between
/// the ears if both were, and otherwise the mean of what there is. Nil for fewer
/// than two joints, since a lone one is often a mistake.
public func headCenter(_ joints: [HeadJoint: Point]) -> Point? {
    if let left = joints[.leftEar], let right = joints[.rightEar] {
        return Point((left.x + right.x) / 2, (left.y + right.y) / 2)
    }
    guard joints.count >= 2 else { return nil }
    let n = Double(joints.count)
    return Point(joints.values.map(\.x).reduce(0, +) / n, joints.values.map(\.y).reduce(0, +) / n)
}

/// A face's box, as Vision gives it: about from the eyebrows to the chin.
public struct Face: Sendable, Hashable {
    public var center: Point
    public var height: Double

    public init(center: Point, height: Double) {
        self.center = center
        self.height = height
    }

    /// The center of the head it's on. The joints of the same head average 0.2 of
    /// the box's height above its middle, so this agrees with `headCenter` of them,
    /// and a head doesn't jump when only one of the two finds it.
    public var head: Point { Point(center.x, center.y - 0.2 * height) }
}

/// About how tall a face is, from the distance between the ears or the shoulders, for a
/// head found by its body. From the side each looks shorter, so it's the larger of the two.
public func faceHeight(ears: Double?, shoulders: Double?) -> Double? {
    [ears.map { 1.1 * $0 }, shoulders.map { 0.55 * $0 }].compactMap { $0 }.max()
}

/// Every head, once each: all the faces, and then the heads found by their bodies
/// that aren't one of those, such as people looking away.
public func combineHeads(faces: [Face], bodies: [Sighting]) -> [Sighting] {
    faces.map { Sighting(center: $0.head, size: $0.height) } + bodies.filter { body in
        !faces.contains { body.center.distance(to: $0.head) < 0.75 * $0.height }
    }
}
