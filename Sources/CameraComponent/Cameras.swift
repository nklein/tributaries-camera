import AVFoundation
import CameraCore

/// Every camera attached now, with the system's default first.
public func attachedCameras() -> [CameraInfo] {
    let found = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
        mediaType: .video, position: .unspecified
    ).devices.map { CameraInfo(id: $0.uniqueID, name: $0.localizedName) }
    guard let first = AVCaptureDevice.default(for: .video)?.uniqueID else { return found }
    return found.filter { $0.id == first } + found.filter { $0.id != first }
}
