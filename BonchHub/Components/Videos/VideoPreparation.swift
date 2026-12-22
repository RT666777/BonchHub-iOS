import AVFoundation
import CoreMedia
import UIKit
import VideoToolbox

nonisolated struct PreparedVideo: Sendable {
    let fileURL: URL
    let pixelWidth: Int
    let pixelHeight: Int
    let durationMs: Int
    let hasAudio: Bool
    let sizeBytes: Int
    let poster: UIImage
}

nonisolated enum VideoPreparation {
    static let maxBytes = 64 * 1024 * 1024

    enum Failure: LocalizedError {
        case unreadable
        case tooLong
        case diskFull

        var errorDescription: String? {
            switch self {
            case .unreadable: "Не удалось прочитать видео. Попробуйте другое."
            case .tooLong: "Видео больше 64 МБ даже после сжатия. Обрежьте его и отправьте снова."
            case .diskFull: "Не хватает места на устройстве, чтобы подготовить видео."
            }
        }
    }

    private struct Rung {
        let maxLongSide: CGFloat
        let maxShortSide: CGFloat
        let qualityBitrate: Double
        let floorBitrate: Double
    }

    private static let rungs = [
        Rung(maxLongSide: 1920, maxShortSide: 1080, qualityBitrate: 8_000_000, floorBitrate: 2_500_000),
        Rung(maxLongSide: 1280, maxShortSide: 720, qualityBitrate: 4_500_000, floorBitrate: 1_200_000),
    ]
    private static let audioBitrate: Double = 128_000
    private static let budgetShare = 0.9

    static let temporaryDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("video-drafts", isDirectory: true)

    static func prepare(source: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> PreparedVideo {
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure.unreadable
        }
        let (naturalSize, transform, frameRate, formats) = try await track.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions
        )
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw Failure.unreadable }
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let audioFormats = try await audioTracks.first?.load(.formatDescriptions) ?? []

        let display = naturalSize.applying(transform)
        let displaySize = CGSize(width: abs(display.width), height: abs(display.height))
        let sourceBytes = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max

        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        try checkFreeSpace(needed: min(sourceBytes, maxBytes) * 2)

        let output = temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        let codec = formats.first.map { CMFormatDescriptionGetMediaSubType($0) }
        let audioCodec = audioFormats.first.map { CMFormatDescriptionGetMediaSubType($0) }
        let fitsAsIs = sourceBytes <= maxBytes
            && [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC].contains(codec ?? 0)
            && (audioCodec == nil || audioCodec == kAudioFormatMPEG4AAC)
            && max(displaySize.width, displaySize.height) <= 1920
            && min(displaySize.width, displaySize.height) <= 1088
            && frameRate <= 61

        if fitsAsIs, (try? await passthrough(asset, to: output, progress: progress)) != nil,
           fileSize(output) <= maxBytes {
            return try await finished(output, displaySize: displaySize, duration: duration, hasAudio: !audioTracks.isEmpty)
        }
        try? FileManager.default.removeItem(at: output)

        for rung in rungs {
            let budget = Double(maxBytes) * budgetShare * 8 / duration - (audioTracks.isEmpty ? 0 : audioBitrate)
            guard budget >= rung.floorBitrate else { continue }
            var bitrate = min(rung.qualityBitrate, budget)
            let size = fitted(displaySize, into: rung)
            for _ in 0..<2 {
                try await transcode(
                    asset,
                    videoTrack: track,
                    hasAudio: !audioTracks.isEmpty,
                    frameRate: frameRate,
                    size: size,
                    bitrate: bitrate,
                    to: output,
                    progress: progress
                )
                if fileSize(output) <= maxBytes {
                    return try await finished(output, displaySize: size, duration: duration, hasAudio: !audioTracks.isEmpty)
                }
                try? FileManager.default.removeItem(at: output)
                bitrate *= 0.8
                guard bitrate >= rung.floorBitrate else { break }
            }
        }
        throw Failure.tooLong
    }

    struct Preview: Sendable {
        let poster: UIImage
        let displaySize: CGSize
        let durationMs: Int
        let hasAudio: Bool
    }

    static func preview(of source: URL) async -> Preview? {
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (naturalSize, transform) = try? await track.load(.naturalSize, .preferredTransform),
              let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 else {
            return nil
        }
        let hasAudio = !((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        guard let (cgImage, _) = try? await generator.image(at: CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)) else {
            return nil
        }
        let display = naturalSize.applying(transform)
        return Preview(
            poster: UIImage(cgImage: cgImage),
            displaySize: CGSize(width: abs(display.width), height: abs(display.height)),
            durationMs: Int((duration * 1000).rounded()),
            hasAudio: hasAudio
        )
    }

    static func discard(_ video: PreparedVideo) {
        try? FileManager.default.removeItem(at: video.fileURL)
    }

    private static func passthrough(_ asset: AVURLAsset, to output: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw Failure.unreadable
        }
        session.shouldOptimizeForNetworkUse = true
        session.metadataItemFilter = .forSharing()
        let watcher = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case let .exporting(exportProgress) = state {
                    progress(exportProgress.fractionCompleted)
                }
            }
        }
        defer { watcher.cancel() }
        try await session.export(to: output, as: .mp4)
    }

    private static func fitted(_ size: CGSize, into rung: Rung) -> CGSize {
        let long = max(size.width, size.height)
        let short = min(size.width, size.height)
        let scale = min(1, rung.maxLongSide / long, rung.maxShortSide / short)
        func even(_ value: CGFloat) -> CGFloat { max(2, (value * scale / 2).rounded() * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }

    private static func transcode(
        _ asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        hasAudio: Bool,
        frameRate: Float,
        size: CGSize,
        bitrate: Double,
        to output: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try? FileManager.default.removeItem(at: output)
        let duration = try await asset.load(.duration)

        let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        if frameRate > 61 {
            composition.frameDuration = CMTime(value: 1, timescale: 30)
            composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        }
        let outputFrameRate = frameRate > 61 ? 30 : max(1, frameRate)

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [videoTrack],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        )
        videoOutput.videoComposition = composition
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw Failure.unreadable }
        reader.add(videoOutput)

        var audioOutput: AVAssetReaderAudioMixOutput?
        let audioTracks = hasAudio ? try await asset.loadTracks(withMediaType: .audio) : []
        if !audioTracks.isEmpty {
            let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
            output.alwaysCopiesSampleData = false
            if reader.canAdd(output) {
                reader.add(output)
                audioOutput = output
            }
        }

        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = []
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoExpectedSourceFrameRateKey: outputFrameRate,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main_AutoLevel as String,
            ],
        ])
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw Failure.unreadable }
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if audioOutput != nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: 44_100,
                AVEncoderBitRateKey: audioBitrate,
            ])
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioInput = input
            }
        }

        guard reader.startReading(), writer.startWriting() else {
            throw writer.error ?? reader.error ?? Failure.unreadable
        }
        writer.startSession(atSourceTime: .zero)

        let totalSeconds = max(duration.seconds, 0.001)
        let pump = SamplePump(reader: reader, writer: writer)
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await pump.drain(videoOutput, into: videoInput, queue: "video") { time in
                        progress(min(0.99, time.seconds / totalSeconds))
                    }
                }
                if let audioOutput, let audioInput {
                    group.addTask {
                        await pump.drain(audioOutput, into: audioInput, queue: "audio", onTime: nil)
                    }
                }
            }
        } onCancel: {
            reader.cancelReading()
            writer.cancelWriting()
        }
        try Task.checkCancellation()

        if reader.status == .failed {
            writer.cancelWriting()
            throw reader.error ?? Failure.unreadable
        }
        await writer.finishWriting()
        if writer.status != .completed {
            if (writer.error as NSError?)?.code == AVError.diskFull.rawValue { throw Failure.diskFull }
            throw writer.error ?? Failure.unreadable
        }
        progress(1)
    }

    private static func finished(_ url: URL, displaySize: CGSize, duration: Double, hasAudio: Bool) async throws -> PreparedVideo {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        let at = CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)
        let (cgImage, _) = try await generator.image(at: at)
        let poster = UIImage(cgImage: cgImage)

        let width = cgImage.width >= cgImage.height ? max(displaySize.width, displaySize.height) : min(displaySize.width, displaySize.height)
        let height = cgImage.width >= cgImage.height ? min(displaySize.width, displaySize.height) : max(displaySize.width, displaySize.height)
        return PreparedVideo(
            fileURL: url,
            pixelWidth: Int(width.rounded()),
            pixelHeight: Int(height.rounded()),
            durationMs: Int((duration * 1000).rounded()),
            hasAudio: hasAudio,
            sizeBytes: fileSize(url),
            poster: poster
        )
    }

    private static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int.max
    }

    private static func checkFreeSpace(needed: Int) throws {
        let values = try? temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available < Int64(needed) {
            throw Failure.diskFull
        }
    }
}

nonisolated private final class SamplePump: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter

    init(reader: AVAssetReader, writer: AVAssetWriter) {
        self.reader = reader
        self.writer = writer
    }

    private struct Lane: @unchecked Sendable {
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
    }

    func drain(
        _ output: AVAssetReaderOutput,
        into input: AVAssetWriterInput,
        queue label: String,
        onTime: (@Sendable (CMTime) -> Void)?
    ) async {
        let lane = Lane(output: output, input: input)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "video-preparation.\(label)")
            var finished = false
            lane.input.requestMediaDataWhenReady(on: queue) { [self] in
                let input = lane.input
                let output = lane.output
                guard !finished else { return }
                while input.isReadyForMoreMediaData {
                    guard reader.status == .reading, writer.status == .writing,
                          let sample = output.copyNextSampleBuffer() else {
                        input.markAsFinished()
                        finished = true
                        continuation.resume()
                        return
                    }
                    onTime?(CMSampleBufferGetPresentationTimeStamp(sample))
                    if !input.append(sample) {
                        input.markAsFinished()
                        finished = true
                        continuation.resume()
                        return
                    }
                }
            }
        }
    }
}
