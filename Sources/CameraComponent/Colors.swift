import CameraCore
import CoreVideo

/// The colors on a grid of points in part of a 32BGRA picture.
func colors(in box: Box, of image: CVPixelBuffer, geometry: FrameGeometry) -> [(red: Double, green: Double, blue: Double)] {
    guard CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA,
          CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess
    else { return [] }
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(image) else { return [] }
    let bytes = base.assumingMemoryBound(to: UInt8.self)
    let row = CVPixelBufferGetBytesPerRow(image)
    let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
    let scale = Double(max(width, height))
    let steps = 16
    var result: [(red: Double, green: Double, blue: Double)] = []
    result.reserveCapacity(steps * steps)
    for i in 0..<steps {
        for j in 0..<steps {
            let x = box.left + (box.right - box.left) * (Double(i) + 0.5) / Double(steps)
            let y = box.top + (box.bottom - box.top) * (Double(j) + 0.5) / Double(steps)
            // The points are mirrored, if anything is, but the picture never is.
            let px = Int(geometry.mirrored ? Double(width) - x * scale : x * scale), py = Int(y * scale)
            guard (0..<width).contains(px), (0..<height).contains(py) else { continue }
            let p = bytes + py * row + px * 4
            result.append((Double(p[2]) / 255, Double(p[1]) / 255, Double(p[0]) / 255))
        }
    }
    return result
}
