@preconcurrency import AVFoundation
import CameraCore
import Synchronization

/// One camera's video. Frames arrive one at a time on a queue of their own, and
/// any that come while the last is still being handled are dropped.
///
/// `@unchecked Sendable`: the session and everything about it are touched only on
/// `control`, and the handler is called only on `frames`.
final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Status: Sendable, Equatable {
        case off
        case starting
        case on(camera: String)
        case failed(String)
    }

    /// Called for each frame, with its capture time in seconds since 1970.
    private let onFrame: @Sendable (CVPixelBuffer, Double) -> Void
    private let onStatus: @Sendable (Status) -> Void

    private let control = DispatchQueue(label: "tributaries.camera.control")
    private let frames = DispatchQueue(label: "tributaries.camera.frames", qos: .userInitiated)

    // Only on `control`.
    private var wantedRunning = false
    private var wantedCamera = ""
    private var session: AVCaptureSession?
    private var openID: String?
    private var sessionObserver: (any NSObjectProtocol)?
    private var deviceObservers: [any NSObjectProtocol] = []

    /// Turns the picture upright as an iPhone or iPad is turned. Set before the
    /// session starts, and then used only on `frames`.
    private let rotation = Mutex<AVCaptureDevice.RotationCoordinator?>(nil)

    init(
        onFrame: @escaping @Sendable (CVPixelBuffer, Double) -> Void,
        onStatus: @escaping @Sendable (Status) -> Void
    ) {
        self.onFrame = onFrame
        self.onStatus = onStatus
        super.init()
        // A camera unplugged while in use, or plugged in while wanted.
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            deviceObservers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.control.async { self.apply() }
            })
        }
    }

    /// Uses this camera, by unique ID or name, or the system's default if empty.
    func setCamera(_ camera: String) {
        control.async {
            self.wantedCamera = camera
            self.apply()
        }
    }

    func setRunning(_ running: Bool) {
        control.async {
            self.wantedRunning = running
            self.apply()
        }
    }

    /// Turns the camera off for good.
    func close() async {
        await withCheckedContinuation { done in
            control.async {
                self.wantedRunning = false
                self.apply()
                self.deviceObservers.forEach(NotificationCenter.default.removeObserver)
                self.deviceObservers = []
                done.resume()
            }
        }
    }

    // MARK: On `control`

    /// Makes the session match what's wanted.
    private func apply() {
        guard wantedRunning else {
            shut()
            onStatus(.off)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            onStatus(.starting)
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                guard let self else { return }
                self.control.async { self.apply() }
            }
            return
        default:
            shut()
            onStatus(.failed("No permission to use the camera. Allow it in Settings, under Privacy & Security."))
            return
        }
        do {
            let camera = try resolve()
            if openID == camera.id, session?.isRunning == true { return }
            shut()
            onStatus(.starting)
            try open(camera)
            onStatus(.on(camera: camera.name))
        } catch {
            shut()
            onStatus(.failed("\(error)"))
        }
    }

    private func resolve() throws -> CameraInfo {
        let cameras = attachedCameras()
        if !wantedCamera.isEmpty { return try chooseCamera(wantedCamera, from: cameras) }
        // Stay with the one in use, even if the system's default changes.
        if let current = cameras.first(where: { $0.id == openID }) { return current }
        guard let first = cameras.first else { throw CaptureError("No camera is attached.") }
        return first
    }

    private func open(_ camera: CameraInfo) throws {
        guard let device = AVCaptureDevice(uniqueID: camera.id) else {
            throw CaptureError("\(camera.name) is gone.")
        }
        let session = AVCaptureSession()
        session.beginConfiguration()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CaptureError("\(camera.name) can't be used.") }
        session.addInput(input)
        session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: frames)
        guard session.canAddOutput(output) else { throw CaptureError("\(camera.name) gives no video.") }
        session.addOutput(output)
        // `mirror` does this, so that every camera starts out the same way around.
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        session.commitConfiguration()

        #if os(iOS)
        rotation.withLock { $0 = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil) }
        #endif
        sessionObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil
        ) { [weak self] note in
            let message = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription
            guard let self else { return }
            self.control.async {
                guard self.openID == camera.id else { return }
                self.shut()
                self.onStatus(.failed(message ?? "\(camera.name) stopped."))
            }
        }
        self.session = session
        openID = camera.id
        session.startRunning()
        guard session.isRunning else { throw CaptureError("\(camera.name) didn't start.") }
    }

    private func shut() {
        if let sessionObserver { NotificationCenter.default.removeObserver(sessionObserver) }
        sessionObserver = nil
        session?.stopRunning()
        session = nil
        openID = nil
        rotation.withLock { $0 = nil }
        // Let the last frame finish, so that none arrives after this.
        frames.sync {}
    }

    // MARK: On `frames`

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        #if os(iOS)
        if let angle = rotation.withLock({ $0?.videoRotationAngleForHorizonLevelCapture }),
           connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle)
        {
            connection.videoRotationAngle = angle
        }
        #endif
        guard let image = sample.imageBuffer else { return }
        // Capture times are on the host's clock, so this is how long ago it was.
        let age = CMClockGetTime(CMClockGetHostTimeClock()).seconds - sample.presentationTimeStamp.seconds
        let now = Date().timeIntervalSince1970
        onFrame(image, age.isFinite && (0..<5).contains(age) ? now - age : now)
    }
}

struct CaptureError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}
