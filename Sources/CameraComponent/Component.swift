import CameraCore
import CoreGraphics
import CoreVideo
import Foundation
import Synchronization
import TributariesKit
import TributariesUI
import VideoToolbox

let cameraSchema: JSONValue = [
    "type": "object",
    "additionalProperties": false,
    "properties": [
        "camera": [
            "type": "string", "default": "",
            "description": .string(
                "Which camera to use, by name or unique ID; empty for the system's default. "
                    + "A name that isn't attached is refused, with a list of those that are."
            ),
        ],
        "mode": [
            "type": "string", "enum": ["heads", "hands", "fingertips"], "default": "heads",
            "description": .string(
                "What to find: the center of each head, the middle of each palm, or each fingertip, "
                    + "with IDs such as h1, hand1, and hand1-index. Changing it starts the tracking over."
            ),
        ],
        "max_hands": [
            "type": "integer", "minimum": 1, "maximum": 20, "default": 6,
            "description": "The most hands to look for at once. More take longer.",
        ],
        "mirror": [
            "type": "boolean", "default": false,
            "description": "Flip left and right, both in the picture and in the output.",
        ],
        "min_confidence": [
            "type": "number", "minimum": 0, "maximum": 1, "default": 0.3,
            "description": "How sure the detection must be of a face, or of a joint of a body or a hand, to use it.",
        ],
        "hold_s": [
            "type": "number", "minimum": 0, "maximum": 10, "default": 0.5,
            "description": "How long something stays about where it was last seen once it's hidden, in seconds.",
        ],
        "behind_s": [
            "type": "number", "minimum": 0, "maximum": 60, "default": 3,
            "description": "How long someone, or a hand, is kept while hidden behind another, in seconds.",
        ],
        "rate_hz": [
            "type": "number", "exclusiveMinimum": 0, "maximum": 120, "default": 60,
            "description": "The most frames per second to emit. There's never more than one per camera frame.",
        ],
    ],
]

/// The camera factory. Each instance shows its video as a `.content` surface, with
/// what it found drawn on top.
public func makeCameraSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "camera",
        description: "Finds people with a camera on this device. Emits the (x, y) of each head, hand, or "
            + "fingertip: the origin is at the top left, y goes down, and the picture's longer side spans 0 to 1. "
            + "The camera is on only while the instance is running.",
        input: nil,
        output: PortSpec(.single, 2),
        configSchema: cameraSchema,
        makeModel: { id in await CameraSource.make(id: id, surfaces: surfaces) }
    )
}

/// What a camera looks for.
enum Mode: String, Sendable {
    case heads, hands, fingertips
}

/// What one camera frame gave.
struct Detection: Sendable {
    var number = 0
    /// When the frame was captured, in seconds since 1970.
    var time: Double
    var found: [Tracked]
    /// The frame's own picture, so the dots line up with it. Nil if no view wants it.
    var picture: CGImage?
    var size: CGSize
    /// How long the detection took, in seconds.
    var took: Double
}

/// One instance: a camera, the detection, and the tracking. Detection runs on the
/// capture's queue, one frame at a time; `advance` only hands over what it found.
final class CameraSource: Model {
    private struct Settings: Equatable {
        var mode = Mode.heads
        var maxHands = 6
        var mirror = false
        var minConfidence = 0.3
    }

    private struct State {
        var settings = Settings()
        /// One for each kind of thing, so that going back to heads doesn't reuse an ID.
        var heads = Tracker(prefix: "h")
        var hands = Tracker(prefix: "hand")
        var fingertips = FingertipTracker()
        var latest: Detection?
        var emitted = 0
        var count = 0
        var status = Capture.Status.off
        var error: String?
        var fps = 0.0

        mutating func clearTracking() {
            heads.clear()
            hands.clear()
            fingertips.clear()
        }
    }

    /// What one frame showed, not yet tracked.
    private enum Seen {
        case heads([Sighting])
        case hands([Hand])
    }

    let id: String
    private let state = Mutex(State())
    private let surfaces: (any SurfaceHost)?
    private let capture = Mutex<Capture?>(nil)
    private let viewers = Mutex(0)
    private let headDetector = HeadDetector()
    private let handDetector = HandDetector()

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> CameraSource {
        let source = CameraSource(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, preferredSize: CGSize(width: 800, height: 450)) {
            CameraView(source: source)
        })
        return source
    }

    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
        let capture = Capture(
            onFrame: { [weak self] image, time in self?.process(image, capturedAt: time) },
            onStatus: { [weak self] status in self?.statusChanged(status) }
        )
        self.capture.withLock { $0 = capture }
    }

    // MARK: Model

    func configure(_ config: [String: JSONValue]) throws {
        let camera = config["camera"]?.stringValue ?? ""
        if !camera.isEmpty {
            do {
                _ = try chooseCamera(camera, from: attachedCameras())
            } catch let error as CameraChoiceError {
                throw ConfigError("camera: \(error)")
            }
        }
        state.withLock { s in
            let settings = Settings(
                mode: config["mode"]?.stringValue.flatMap(Mode.init) ?? .heads,
                maxHands: config["max_hands"]?.doubleValue.map { Int($0) } ?? 6,
                mirror: config["mirror"]?.boolValue ?? false,
                minConfidence: config["min_confidence"]?.doubleValue ?? 0.3
            )
            // Everything is somewhere else, or something else, so start over.
            if settings.mirror != s.settings.mirror || settings.mode != s.settings.mode { s.clearTracking() }
            s.settings = settings
            let hold = config["hold_s"]?.doubleValue ?? 0.5, behind = config["behind_s"]?.doubleValue ?? 3
            s.heads.hold = hold
            s.heads.behind = behind
            s.hands.hold = hold
            s.hands.behind = behind
            s.fingertips.hold = hold
        }
        capture.withLock { $0 }?.setCamera(camera)
    }

    func reset() {
        state.withLock { $0.clearTracking() }
    }

    func runStateChanged(_ state: RunState) {
        capture.withLock { $0 }?.setRunning(state == .running)
    }

    /// The latest detection, once. Nil, which emits nothing, until the next one: a
    /// camera that's off or unplugged isn't the same as one that sees nobody.
    func advance(now: Double, inputs: [Snapshot?]) -> [EntryKey: [Double]]? {
        state.withLock { s in
            guard let latest = s.latest, latest.number != s.emitted else { return nil }
            s.emitted = latest.number
            return Dictionary(uniqueKeysWithValues: latest.found.map { (EntryKey.single($0.id), [$0.center.x, $0.center.y]) })
        }
    }

    func exit() async {
        let capture = capture.withLock { c in
            defer { c = nil }
            return c
        }
        await capture?.close()
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }

    // MARK: From the capture

    func process(_ image: CVPixelBuffer, capturedAt time: Double) {
        let settings = state.withLock { $0.settings }
        let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        let geometry = FrameGeometry(width: size.width, height: size.height, mirrored: settings.mirror)
        let clock = ContinuousClock()
        let start = clock.now
        let seen: Seen
        do {
            seen = switch settings.mode {
            case .heads:
                .heads(try headDetector.heads(in: image, geometry: geometry, minConfidence: settings.minConfidence))
            case .hands, .fingertips:
                .hands(try handDetector.hands(
                    in: image, geometry: geometry, minConfidence: settings.minConfidence, most: settings.maxHands
                ))
            }
        } catch {
            state.withLock { $0.error = "Detection failed: \(error.localizedDescription)" }
            return
        }
        let took = (clock.now - start) / .seconds(1)
        var picture: CGImage?
        if viewers.withLock({ $0 > 0 }) {
            VTCreateCGImageFromCVPixelBuffer(image, options: nil, imageOut: &picture)
        }
        state.withLock { s in
            // Found with the old settings: the wrong things, or the wrong way around.
            guard s.settings == settings else { return }
            if let last = s.latest?.time, time > last, time - last < 2 {
                s.fps = s.fps == 0 ? 1 / (time - last) : s.fps * 0.9 + 0.1 / (time - last)
            }
            s.count += 1
            s.error = nil
            let found: [Tracked]
            switch seen {
            case let .heads(heads):
                found = s.heads.update(heads, at: time)
            case let .hands(hands):
                let palms = s.hands.update(hands.map(\.palm), at: time)
                found = settings.mode == .hands ? palms : s.fingertips.update(palms, hands, at: time)
            }
            s.latest = Detection(
                number: s.count, time: time, found: found,
                picture: picture, size: size, took: took
            )
        }
    }

    private func statusChanged(_ status: Capture.Status) {
        state.withLock { s in
            if status != s.status { s.fps = 0 }
            s.status = status
            s.error = nil
            if case .on = status { return }
            s.latest = nil
        }
    }

    // MARK: For the view

    /// Pictures are made only while a view is showing.
    func viewAppeared() { viewers.withLock { $0 += 1 } }
    func viewDisappeared() { viewers.withLock { $0 -= 1 } }

    struct Scene {
        var detection: Detection?
        var mirrored: Bool
        /// What to say at the bottom.
        var caption: String
    }

    var scene: Scene {
        state.withLock { s in
            let caption: String = switch s.status {
            case .off: "Paused; the camera is off"
            case .starting: "Starting the camera…"
            case let .failed(why): why
            case let .on(camera):
                if let error = s.error {
                    error
                } else if let d = s.latest {
                    "\(camera) · \(d.found.count) found · \(Int(s.fps.rounded())) fps · "
                        + "\(Int((d.took * 1000).rounded())) ms to detect"
                } else {
                    "\(camera) · waiting for video"
                }
            }
            return Scene(detection: s.latest, mirrored: s.settings.mirror, caption: caption)
        }
    }
}
