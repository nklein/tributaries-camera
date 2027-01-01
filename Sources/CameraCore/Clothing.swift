/// A part of the picture, in the same units as points.
public struct Box: Sendable, Equatable {
    public var left, top, right, bottom: Double

    public init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }
}

/// Where each head's clothing shows: the chest below it. Nil if its size isn't known,
/// too little is in the picture, or someone else is close enough to be in the way.
/// `width` and `height` are the picture's, in the same units as the heads.
public func clothingBoxes(below heads: [Sighting], width: Double, height: Double) -> [Box?] {
    heads.enumerated().map { i, head in
        guard let size = head.size else { return nil }
        for (j, other) in heads.enumerated() where j != i {
            if abs(other.center.x - head.center.x) < 0.9 * (size + (other.size ?? size)) { return nil }
        }
        let box = Box(
            left: max(head.center.x - 0.8 * size, 0), top: head.center.y + 1.4 * size,
            right: min(head.center.x + 0.8 * size, width), bottom: min(head.center.y + 3.4 * size, height)
        )
        return box.right - box.left >= 0.8 * size && box.bottom - box.top >= 0.5 * size ? box : nil
    }
}

/// How much of each color there is, as shares that add up to 1: eight hues, and dark,
/// middling, and light grays. Takes red, green, and blue from 0 to 1.
public func colorShares(_ colors: [(red: Double, green: Double, blue: Double)]) -> [Double] {
    // A little of everything, so that a few stray pixels don't count for much.
    var counts = [Double](repeating: 0.01 * Double(max(colors.count, 1)), count: 11)
    for (red, green, blue) in colors {
        let most = max(red, green, blue), spread = most - min(red, green, blue)
        if most < 0.15 || spread < 0.25 * most {
            counts[most < 0.25 ? 8 : most < 0.65 ? 9 : 10] += 1
            continue
        }
        var hue = most == red ? (green - blue) / spread
            : most == green ? 2 + (blue - red) / spread
            : 4 + (red - green) / spread
        if hue < 0 { hue += 6 }
        // Shared between the two nearest hues, so that one on the edge doesn't flip.
        let place = hue / 6 * 8, lower = Int(place), part = place - Double(lower)
        counts[lower % 8] += 1 - part
        counts[(lower + 1) % 8] += part
    }
    let total = counts.reduce(0, +)
    return counts.map { $0 / total }
}
