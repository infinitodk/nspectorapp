import XCTest
import AVFoundation
import CoreImage
import simd
@testable import Nspector

@MainActor
final class RoomVideoTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("room-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private func video(at url: URL, orientation: UIInterfaceOrientation = .portrait) async throws -> WrittenRoomVideo {
        let writer = try RoomVideoWriter(url: url, orientation: orientation)
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer), kCVReturnSuccess)
        let image = CIImage(color: CIColor(red: 0.1, green: 0.3, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 240))
        CIContext().render(image, to: buffer!)
        for index in 0..<18 {
            writer.append(buffer!, timestamp: 100 + Double(index) / 15)
            try await Task.sleep(for: .milliseconds(50))
        }
        return try await writer.finish()
    }
    func testCameraFramesProduceBoundedPortraitVideoWithoutAccessingCamera() async throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let result = try await video(at: directory.appendingPathComponent("room.mp4"))
        XCTAssertEqual(result.firstFrameTime, 100)
        let asset = AVURLAsset(url: result.url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 720, height: 1280))
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 0.5)
        XCTAssertLessThan(try result.url.resourceValues(forKeys: [.fileSizeKey]).fileSize!, RoomVideoSettings.maximumBytes)
    }
    func testNarrationMergesIntoTheRoomVideoWithAnOffset() async throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let result = try await video(at: directory.appendingPathComponent("camera.mp4"), orientation: .landscapeLeft)
        let audioURL = directory.appendingPathComponent("voice.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200)!
        buffer.frameLength = 88_200
        memset(buffer.floatChannelData![0], 0, Int(buffer.frameLength) * MemoryLayout<Float>.size)
        do { let audio = try AVAudioFile(forWriting: audioURL, settings: format.settings); try audio.write(from: buffer) }
        let output = try await RoomVideoMuxer.merge(video: result.url, audio: audioURL, audioOffset: -0.15, output: directory.appendingPathComponent("narrated.mp4"))
        let asset = AVURLAsset(url: output)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 0.5)
    }
    func testEmptyRecordingFailsRatherThanReturningAnUnplayableFile() async throws {
        let directory = try directory(); defer { try? FileManager.default.removeItem(at: directory) }
        let writer = try RoomVideoWriter(url: directory.appendingPathComponent("empty.mp4"), orientation: .portrait)
        do { _ = try await writer.finish(); XCTFail("An empty scan must not claim to contain video") } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
    }
    func testOldFloorPlansRemainViewableIn3DWithoutAStoredModel() throws {
        var transform = matrix_identity_float4x4; transform.columns.3 = SIMD4<Float>(2, 1.2, 0, 1)
        let wall = RoomScanSurface(id: UUID(), kind: "wall", width: 4, height: 2.4, transform: transform)
        let scan = RoomScanData(capturedAt: "2026-12-10T12:00:00Z", surfaces: [wall])
        XCTAssertNil(scan.captureId)
        let scene = Room3DScene.planScene(scan)
        XCTAssertEqual(scene.rootNode.childNodes.count, 1)
        XCTAssertEqual(scene.rootNode.childNodes.first?.position.x, 2)
        XCTAssertEqual(scene.rootNode.childNodes.first?.position.y ?? 0, 1.2, accuracy: 0.01)
    }
}
