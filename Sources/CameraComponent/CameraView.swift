import CameraCore
import SwiftUI
import TributariesUI

/// The camera's picture, as large as fits, with a dot and an ID on each thing
/// found: a ring, rather than a dot, where a hidden one should be.
struct CameraView: View {
    let source: CameraSource

    var body: some View {
        TimelineView(.animation) { timeline in
            CameraCanvas(scene: source.scene, date: timeline.date)
        }
        .onAppear { source.viewAppeared() }
        .onDisappear { source.viewDisappeared() }
    }
}

/// The drawing, apart so that tests can render it.
struct CameraCanvas: View {
    let scene: CameraSource.Scene
    let date: Date

    var body: some View {
        Canvas { context, size in
            _ = date  // a Canvas in a TimelineView redraws only if it reads the date
            if let detection = scene.detection { draw(detection, in: size, context) }
        }
        .background(.black)
        .overlay(alignment: .bottomLeading) {
            Text(scene.caption)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.black.opacity(0.6), in: .capsule)
                .padding(8)
        }
    }

    private func draw(_ detection: Detection, in size: CGSize, _ context: GraphicsContext) {
        let frame = fitted(detection.size, in: size)
        if let picture = detection.picture {
            var flipped = context
            if scene.mirrored {
                flipped.translateBy(x: 2 * frame.midX, y: 0)
                flipped.scaleBy(x: -1, y: 1)
            }
            flipped.draw(Image(decorative: picture, scale: 1), in: frame)
        }
        let unit = UnitSquare(size: frame.size)
        for thing in detection.found {
            let id = thing.id
            let p = unit.toView(CGPoint(x: thing.center.x, y: thing.center.y))
            let center = CGPoint(x: frame.minX + p.x, y: frame.minY + p.y)
            // Fingertips crowd together, so they're drawn smaller: `1 index` for `hand1-index`.
            let parts = id.split(separator: "-")
            let small = parts.count > 1
            let radius: CGFloat = small ? 5 : 9
            let label = small ? "\(parts[0].drop { !$0.isNumber }) \(parts[1])" : id
            let dot = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            if thing.sighting == nil {
                context.stroke(dot, with: .color(.black), lineWidth: 5)
                context.stroke(dot, with: .color(IDColor.color(for: id)), lineWidth: 2.5)
            } else {
                context.fill(dot, with: .color(IDColor.color(for: id)))
                context.stroke(dot, with: .color(.black), lineWidth: 2)
            }
            context.draw(
                Text(label).font(small ? .caption2.bold() : .headline).foregroundStyle(IDColor.color(for: id)),
                at: CGPoint(x: center.x, y: center.y - radius - (small ? 7 : 13))
            )
        }
    }
}

/// The largest rectangle of a picture's shape that fits, centered.
func fitted(_ picture: CGSize, in size: CGSize) -> CGRect {
    guard picture.width > 0, picture.height > 0 else { return .zero }
    let scale = min(size.width / picture.width, size.height / picture.height)
    let fit = CGSize(width: picture.width * scale, height: picture.height * scale)
    return CGRect(
        x: (size.width - fit.width) / 2, y: (size.height - fit.height) / 2, width: fit.width, height: fit.height
    )
}
