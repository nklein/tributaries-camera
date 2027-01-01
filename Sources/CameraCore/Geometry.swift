/// A position in an image: x right, y down.
public struct Point: Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: Point) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}

/// Converts Vision's positions to the ones Tributaries components use. Vision's
/// origin is at the bottom left, and each axis spans 0 to 1. Ours is at the top
/// left, y goes down, and the image's longer side spans 0 to 1, so that distances
/// are the same in both directions.
public struct FrameGeometry: Sendable, Hashable {
    public var width: Double
    public var height: Double
    /// Whether to flip left and right, as a mirror does.
    public var mirrored: Bool

    public init(width: Double, height: Double, mirrored: Bool = false) {
        self.width = width
        self.height = height
        self.mirrored = mirrored
    }

    public func unit(fromVision x: Double, _ y: Double) -> Point {
        let scale = max(width, height, 1)
        return Point((mirrored ? 1 - x : x) * width / scale, (1 - y) * height / scale)
    }
}
