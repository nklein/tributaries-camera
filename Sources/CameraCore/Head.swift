/// The joints that say where a head is.
public enum HeadJoint: Sendable, Hashable, CaseIterable {
    case nose, leftEye, rightEye, leftEar, rightEar
}

/// The center of a head, from whichever of its joints were found: midway between
/// the ears if both were, and otherwise the mean of what there is. Nil if none.
public func headCenter(_ joints: [HeadJoint: Point]) -> Point? {
    if let left = joints[.leftEar], let right = joints[.rightEar] {
        return Point((left.x + right.x) / 2, (left.y + right.y) / 2)
    }
    guard !joints.isEmpty else { return nil }
    let n = Double(joints.count)
    return Point(joints.values.map(\.x).reduce(0, +) / n, joints.values.map(\.y).reduce(0, +) / n)
}
