import CameraCore
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import SwiftUI
import Testing
import TributariesKit
import TributariesUI
import UniformTypeIdentifiers

@testable import CameraComponent

// None of these turns a camera on.

@MainActor
private final class FakeSurfaces: SurfaceHost {
    var shown: [String: Surface] = [:]
    func show(_ surface: Surface) { shown[surface.id] = surface }
    func remove(id: String) { shown[id] = nil }
}

private func pixelBuffer(width: Int, height: Int, draw: (CGContext) -> Void = { _ in }) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
    let buffer = try #require(made)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let context = try #require(CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ))
    context.setFillColor(CGColor(gray: 0.3, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    draw(context)
    return buffer
}

@Suite struct SpecTests {
    @Test @MainActor func theSchemaIsValidAndTheOutputIsPoints() async throws {
        let surfaces = FakeSurfaces()
        let spec = makeCameraSpec(surfaces: surfaces)
        try checkSchema(cameraSchema)
        #expect(spec.input == nil)
        #expect(spec.output == PortSpec(.single, 2))
        #expect(spec.maxInstances == nil)

        let one = await spec.make("camera#1").component
        let two = await spec.make("camera#2").component
        #expect(surfaces.shown.keys.sorted() == ["camera#1", "camera#2"])
        #expect(surfaces.shown["camera#1"]?.role == .content)
        await one.exit()
        #expect(surfaces.shown.keys.sorted() == ["camera#2"])
        await two.exit()
    }

    @Test func aCameraThatIsNotThereIsRefused() throws {
        let source = CameraSource(id: "camera#1")
        #expect(throws: ConfigError.self) {
            try source.configure(parseConfig(schema: cameraSchema, text: #"{"camera": "no such camera"}"#))
        }
    }
}

@Suite struct SourceTests {
    @Test func eachFrameIsEmittedOnceAndNobodyIsAnEmptyFrame() throws {
        let source = CameraSource(id: "camera#1")
        #expect(source.advance(now: 0, inputs: []) == nil)
        source.process(try pixelBuffer(width: 640, height: 360), capturedAt: 10)
        #expect(source.advance(now: 10.1, inputs: []) == [:])
        #expect(source.advance(now: 10.2, inputs: []) == nil)
    }

    @Test func everyModeTakesAFrame() throws {
        let source = CameraSource(id: "camera#1")
        for mode in ["hands", "fingertips", "heads"] {
            try source.configure(parseConfig(schema: cameraSchema, text: "{\"mode\": \"\(mode)\"}"))
            source.process(try pixelBuffer(width: 640, height: 360), capturedAt: 10)
            #expect(source.advance(now: 10, inputs: []) == [:])
        }
        #expect(throws: ConfigError.self) { try parseConfig(schema: cameraSchema, text: #"{"mode": "feet"}"#) }
    }

    /// Set CAMERA_TEST_PHOTO to a picture of people, and CAMERA_TEST_IMAGES to a
    /// directory to save what the view draws.
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["CAMERA_TEST_PHOTO"] != nil),
        arguments: ["heads", "hands", "fingertips"], [false, true]
    )
    @MainActor func findsThingsInAPhoto(mode: String, mirror: Bool) throws {
        let environment = ProcessInfo.processInfo.environment
        let url = URL(fileURLWithPath: try #require(environment["CAMERA_TEST_PHOTO"]))
        let file = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let photo = try #require(CGImageSourceCreateImageAtIndex(file, 0, nil))
        let buffer = try pixelBuffer(width: photo.width, height: photo.height) {
            $0.draw(photo, in: CGRect(x: 0, y: 0, width: photo.width, height: photo.height))
        }
        let source = CameraSource(id: "camera#1")
        try source.configure(parseConfig(schema: cameraSchema, text: "{\"mode\": \"\(mode)\", \"mirror\": \(mirror)}"))
        source.viewAppeared()
        for i in 0..<Tracker.sightingsNeeded { source.process(buffer, capturedAt: 10 + Double(i) / 30) }
        let detection = try #require(source.scene.detection)
        print("mirror \(mirror): \(detection.found.count) \(mode) in \(Int(detection.took * 1000)) ms")
        #expect(!detection.found.isEmpty)
        if let directory = environment["CAMERA_TEST_IMAGES"] {
            try save(source.scene, to: "\(directory)/\(mode)-\(mirror ? "mirrored" : "plain").png")
        }
    }
}

@Suite struct ColorTests {
    /// The left half red, and the right half blue.
    @Test(arguments: [false, true]) func theColorsAreWhereTheyShouldBe(mirror: Bool) throws {
        let image = try pixelBuffer(width: 640, height: 360) {
            $0.setFillColor(CGColor(red: 0.9, green: 0, blue: 0, alpha: 1))
            $0.fill(CGRect(x: 0, y: 0, width: 320, height: 360))
            $0.setFillColor(CGColor(red: 0, green: 0, blue: 0.9, alpha: 1))
            $0.fill(CGRect(x: 320, y: 0, width: 320, height: 360))
        }
        let geometry = FrameGeometry(width: 640, height: 360, mirrored: mirror)
        let left = colors(in: Box(left: 0.1, top: 0.1, right: 0.4, bottom: 0.5), of: image, geometry: geometry)
        #expect(left.count == 256)
        #expect(left.allSatisfy { mirror ? $0.blue > 0.5 && $0.red < 0.3 : $0.red > 0.5 && $0.blue < 0.3 })
    }
}

@Suite struct DrawingTests {
    @Test func thePictureIsFittedAndCentered() {
        #expect(fitted(CGSize(width: 1600, height: 900), in: CGSize(width: 800, height: 800))
            == CGRect(x: 0, y: 175, width: 800, height: 450))
    }

    /// A dot at the picture's top-left quarter lands there, in its ID's color.
    @Test @MainActor func aDotIsDrawnWhereTheHeadIs() throws {
        let detection = Detection(
            time: 0, found: [Tracked(id: "h1", center: Point(0.25, 0.140625), sighting: 0)], picture: nil,
            size: CGSize(width: 1600, height: 900), took: 0.01
        )
        let scene = CameraSource.Scene(detection: detection, mirrored: false, caption: "")
        let image = try #require(render(scene, CGSize(width: 800, height: 800)))
        let pixel = try rgb(image, x: 200, y: 175 + 112)
        let expected = IDColor.rgb(for: "h1")
        #expect(abs(pixel.0 - expected.red) < 0.1 && abs(pixel.1 - expected.green) < 0.1 && abs(pixel.2 - expected.blue) < 0.1)
    }
}

@MainActor
private func render(_ scene: CameraSource.Scene, _ size: CGSize) -> CGImage? {
    ImageRenderer(content: CameraCanvas(scene: scene, date: .now).frame(width: size.width, height: size.height)).cgImage
}

@MainActor
private func save(_ scene: CameraSource.Scene, to path: String) throws {
    let image = try #require(render(scene, CGSize(width: 1200, height: 800)))
    let out = try #require(CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
}

private func rgb(_ image: CGImage, x: Int, y: Int) throws -> (Double, Double, Double) {
    var bytes = [UInt8](repeating: 0, count: 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
    return (Double(bytes[0]) / 255, Double(bytes[1]) / 255, Double(bytes[2]) / 255)
}
