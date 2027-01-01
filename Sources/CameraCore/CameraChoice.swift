/// A camera attached to this device.
public struct CameraInfo: Sendable, Hashable {
    /// Lasts across unplugging and restarts.
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Why a camera setting doesn't pick a camera.
public struct CameraChoiceError: Error, Equatable, CustomStringConvertible {
    public var description: String
}

/// The camera a setting asks for, by unique ID or by name, ignoring case. Two
/// cameras of the same model can share a name, which then picks neither.
public func chooseCamera(_ wanted: String, from cameras: [CameraInfo]) throws -> CameraInfo {
    if let camera = cameras.first(where: { $0.id == wanted }) { return camera }
    let named = cameras.filter { $0.name.lowercased() == wanted.lowercased() }
    if named.count == 1 { return named[0] }
    let listed = (named.isEmpty ? cameras : named).map { "\"\($0.name)\" (\($0.id))" }.joined(separator: ", ")
    throw CameraChoiceError(description: named.isEmpty
        ? "there is no camera \"\(wanted)\"; the cameras are \(listed.isEmpty ? "none" : listed)"
        : "\(named.count) cameras are named \"\(wanted)\", so give an ID: \(listed)")
}
