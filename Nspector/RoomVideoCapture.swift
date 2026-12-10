import ARKit
import AVFoundation
import CoreImage
import UIKit

struct WrittenRoomVideo {
    let url: URL
    let firstFrameTime: TimeInterval
}

enum RoomVideoSettings {
    static let maximumDuration: TimeInterval = 180
    static let maximumBytes = 64 * 1024 * 1024
    static func imageOrientation(_ orientation: UIInterfaceOrientation) -> CGImagePropertyOrientation {
        switch orientation { case .portraitUpsideDown: .left; case .landscapeLeft: .up; case .landscapeRight: .down; default: .right }
    }
}

final class RoomVideoWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "nspector.room-video.writer", qos: .userInitiated)
    private let lock = NSLock()
    private var framePending = false
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let orientation: CGImagePropertyOrientation
    private let size: CGSize
    private let url: URL
    private var firstTime: TimeInterval?
    private var lastTime: TimeInterval = 0
    private var ended = false

    init(url: URL, orientation: UIInterfaceOrientation) throws {
        self.url = url
        self.orientation = RoomVideoSettings.imageOrientation(orientation)
        size = orientation.isLandscape ? CGSize(width: 1280, height: 720) : CGSize(width: 720, height: 1280)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_800_000, AVVideoExpectedSourceFrameRateKey: 15, AVVideoMaxKeyFrameIntervalKey: 30]])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height), kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        guard writer.canAdd(input) else { throw APIError(status: 0, message: "Videoformatet stöds inte på den här enheten.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? APIError(status: 0, message: "Videon kunde inte startas.") }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ buffer: CVPixelBuffer, timestamp: TimeInterval) {
        lock.lock()
        guard !framePending else { lock.unlock(); return }
        framePending = true; lock.unlock()
        queue.async { [self] in
            defer { lock.lock(); framePending = false; lock.unlock() }
            guard !ended, timestamp.isFinite, writer.status == .writing, input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
            if let firstTime, timestamp <= lastTime + firstTime { return }
            var destination: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess, let destination else { return }
            let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
            let scale = max(size.width / image.extent.width, size.height / image.extent.height)
            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let translated = scaled.transformed(by: CGAffineTransform(translationX: (size.width - scaled.extent.width) / 2 - scaled.extent.minX, y: (size.height - scaled.extent.height) / 2 - scaled.extent.minY))
            context.render(translated, to: destination, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpaceCreateDeviceRGB())
            let start = firstTime ?? timestamp
            let elapsed = timestamp - start
            guard elapsed >= 0, elapsed <= RoomVideoSettings.maximumDuration else { return }
            if adaptor.append(destination, withPresentationTime: CMTime(seconds: elapsed, preferredTimescale: 600)) { firstTime = start; lastTime = elapsed }
        }
    }

    func finish() async throws -> WrittenRoomVideo {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard !ended, let firstTime, writer.status == .writing else {
                    ended = true; writer.cancelWriting()
                    continuation.resume(throwing: writer.error ?? APIError(status: 0, message: "Inga videobilder fångades. Rumsmodellen kan fortfarande sparas.")); return
                }
                ended = true
                writer.endSession(atSourceTime: CMTime(seconds: lastTime + 1.0 / 15, preferredTimescale: 600))
                input.markAsFinished()
                writer.finishWriting { [self] in
                    if writer.status == .completed { continuation.resume(returning: WrittenRoomVideo(url: url, firstFrameTime: firstTime)) }
                    else { continuation.resume(throwing: writer.error ?? APIError(status: 0, message: "Videon kunde inte färdigställas.")) }
                }
            }
        }
    }
    func cancel() { queue.async { [self] in if !ended { ended = true; writer.cancelWriting() } } }
}

enum RoomVideoMuxer {
    static func merge(video: URL, audio: URL, audioOffset: TimeInterval, output: URL) async throws -> URL {
        let source = AVURLAsset(url: video), narration = AVURLAsset(url: audio)
        let composition = AVMutableComposition()
        guard let videoTrack = try await source.loadTracks(withMediaType: .video).first,
              let audioTrack = try await narration.loadTracks(withMediaType: .audio).first,
              let targetVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let targetAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw APIError(status: 0, message: "Röstinspelningen kunde inte läsas.") }
        let duration = try await source.load(.duration)
        try targetVideo.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
        targetVideo.preferredTransform = try await videoTrack.load(.preferredTransform)
        let audioDuration = try await narration.load(.duration).seconds
        let trim = max(-audioOffset, 0), position = max(audioOffset, 0)
        let length = min(audioDuration - trim, duration.seconds - position)
        guard length > 0 else { throw APIError(status: 0, message: "Röstinspelningen saknar ljud för den här videon.") }
        try targetAudio.insertTimeRange(CMTimeRange(start: CMTime(seconds: trim, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600)), of: audioTrack, at: CMTime(seconds: position, preferredTimescale: 600))
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else { throw APIError(status: 0, message: "Videon kunde inte sammanfogas.") }
        try await exporter.export(to: output, as: .mp4)
        return output
    }
}

@MainActor
final class RoomVideoCapture: NSObject {
    private let session: ARSession
    private let writer: RoomVideoWriter
    private let directory: URL
    private var displayLink: CADisplayLink?
    private var audio: AVAudioRecorder?
    private var audioStart: TimeInterval?
    private let started = ProcessInfo.processInfo.systemUptime
    private let limitReached: @MainActor () -> Void
    private var didReachLimit = false
    private var stopped = false
    var elapsed: TimeInterval { max(0, ProcessInfo.processInfo.systemUptime - started) }

    init(session: ARSession, directory: URL, narration: Bool, orientation: UIInterfaceOrientation, limitReached: @escaping @MainActor () -> Void) throws {
        self.session = session; self.directory = directory; self.limitReached = limitReached
        writer = try RoomVideoWriter(url: directory.appendingPathComponent("camera.mp4"), orientation: orientation)
        super.init()
        if narration {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
                try AVAudioSession.sharedInstance().setActive(true)
                let recorder = try AVAudioRecorder(url: directory.appendingPathComponent("narration.m4a"), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
                guard recorder.prepareToRecord() else { throw APIError(status: 0, message: "Mikrofonen kunde inte förberedas.") }
                audioStart = ProcessInfo.processInfo.systemUptime
                guard recorder.record() else { throw APIError(status: 0, message: "Mikrofonen kunde inte startas.") }
                audio = recorder
            } catch { writer.cancel(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation); throw error }
        }
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 15, preferred: 15)
        displayLink = link; link.add(to: .main, forMode: .common)
    }
    @objc private func frame() {
        guard !stopped else { return }
        if elapsed >= RoomVideoSettings.maximumDuration {
            if !didReachLimit { didReachLimit = true; limitReached() }
            return
        }
        if let frame = session.currentFrame { writer.append(frame.capturedImage, timestamp: frame.timestamp) }
    }
    private func stopInputs() {
        displayLink?.invalidate(); displayLink = nil
        audio?.stop()
        if audio != nil { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
    func finish() async throws -> URL {
        guard !stopped else { throw CancellationError() }; stopped = true; stopInputs()
        let video = try await writer.finish()
        let output: URL
        if let audio, let audioStart { output = try await RoomVideoMuxer.merge(video: video.url, audio: audio.url, audioOffset: audioStart - video.firstFrameTime, output: directory.appendingPathComponent("Rumsfilm.mp4")) }
        else { output = video.url }
        let bytes = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard bytes > 0, bytes <= RoomVideoSettings.maximumBytes else { throw APIError(status: 0, message: "Videon blev större än 64 MB. Skanna ett kortare avsnitt.") }
        return output
    }
    func cancel() { stopped = true; stopInputs(); writer.cancel() }
}
