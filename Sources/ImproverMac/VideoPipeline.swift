import AVFoundation
import CoreVideo
import Foundation
import ImproverCore

struct VideoOptions {
    var model: PhotoModel
    var execution: ExecutionChoice
    var outputScale: Int = 2          // Android default
    var aiMaxEdge: Int = 0            // 0 = automatic
    var detailPercent: Double = 85
    var sharpnessPercent: Double = 25
    var hybrid: Bool = true
    var opticalFlow: Bool = false
    var temporalAI: Bool = false
    var denoise: Bool = false
    var motionAdaptive: Bool = false
}

enum VideoError: Error, LocalizedError {
    case noVideoTrack
    case tooLargeForScale
    case readerFailed(String)
    case writerFailed(String)
    case noFrames
    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "The selected video has no recognizable video track."
        case .tooLargeForScale: return "This video is too large for the selected output scale. Choose a lower scale or a smaller input video."
        case .readerFailed(let m): return "Could not read video: \(m)"
        case .writerFailed(let m): return "Could not write video: \(m)"
        case .noFrames: return "No usable video frames were found."
        }
    }
}

/// Video enhancement mirroring Android 1.1.6: decode frames with
/// AVFoundation, run the selected Core ML model per frame (tiled),
/// blend detail/sharpness, encode H.264 MP4, audio tracks copied
/// through unchanged (never silently dropped: failure stops the job).
final class VideoPipeline {
    private let photoPipeline = PhotoPipeline()

    typealias Progress = (_ done: Int, _ total: Int, _ stage: String) -> Void

    func enhanceFrame(_ frame: ImageBuffer, options: VideoOptions,
                      outputWidth: Int, outputHeight: Int,
                      previousSource: ImageBuffer?, previousEnhanced: ImageBuffer?,
                      isCancelled: @escaping () -> Bool) throws -> ImageBuffer {
        var source = frame
        if options.opticalFlow && options.denoise {
            source = VideoCore.temporalDenoise(current: source, previous: previousSource)
        }
        let aiEdge = VideoCore.effectiveAIEdge(
            setting: options.aiMaxEdge,
            sourceLongest: max(source.width, source.height),
            outputLongest: max(outputWidth, outputHeight))
        let input = ImageOps.cappedLongSide(source, maxLongSide: aiEdge)
        let restore = RestoreOptions(model: options.model, execution: options.execution,
                                     aiSize: aiEdge, enhanceFaces: false,
                                     detailPercent: options.detailPercent,
                                     sharpnessPercent: options.sharpnessPercent,
                                     batchCount: 1)
        var result = try photoPipeline.upscale(input, model: options.model, options: restore,
                                               progress: { _, _, _ in }, isCancelled: isCancelled)
        result = ImageOps.resized(result, width: outputWidth, height: outputHeight)
        var detail = options.detailPercent
        if options.motionAdaptive, let previousSource = previousSource,
           previousSource.width == source.width, previousSource.height == source.height {
            detail = VideoCore.motionAdaptiveDetail(
                detailPercent: detail,
                difference: VideoCore.frameDifference(source, previousSource))
        }
        result = ImageOps.adjust(result: result, original: input,
                                 detailPercent: detail,
                                 sharpnessPercent: options.sharpnessPercent)
        if options.opticalFlow && options.temporalAI {
            result = VideoCore.temporalBlend(current: result, previous: previousEnhanced)
        }
        return result
    }

    /// One enhanced preview frame (Android "Compare preview").
    func preview(url: URL, options: VideoOptions,
                 isCancelled: @escaping () -> Bool) throws -> (original: ImageBuffer, enhanced: ImageBuffer) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else {
            throw VideoError.noVideoTrack
        }
        let size = Self.displaySize(track)
        guard let output = VideoCore.outputSize(width: size.width, height: size.height,
                                                scale: options.outputScale) else {
            throw VideoError.tooLargeForScale
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: min(1.0, max(0, asset.duration.seconds / 2)),
                          preferredTimescale: 600)
        var actual = CMTime.zero
        let cgImage = try generator.copyCGImage(at: time, actualTime: &actual)
        let frame = try PhotoIO.buffer(from: cgImage)
        let enhanced = try enhanceFrame(frame, options: options,
                                        outputWidth: output.width, outputHeight: output.height,
                                        previousSource: nil, previousEnhanced: nil,
                                        isCancelled: isCancelled)
        return (frame, enhanced)
    }

    func process(url: URL, options: VideoOptions, outputURL: URL,
                 progress: @escaping Progress,
                 isCancelled: @escaping () -> Bool) throws {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = asset.tracks(withMediaType: .video).first else {
            throw VideoError.noVideoTrack
        }
        let size = Self.displaySize(videoTrack)
        guard let output = VideoCore.outputSize(width: size.width, height: size.height,
                                                scale: options.outputScale) else {
            throw VideoError.tooLargeForScale
        }
        let fps = min(Double(videoTrack.nominalFrameRate > 0 ? videoTrack.nominalFrameRate : 30),
                      VideoCore.maxFPS)
        let totalFrames = max(1, Int(asset.duration.seconds * fps))

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) }
        catch { throw VideoError.readerFailed(error.localizedDescription) }
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw VideoError.readerFailed("video output") }
        reader.add(videoOutput)

        // Audio passthrough: compressed samples copied unchanged.
        var audioPairs: [(AVAssetReaderTrackOutput, AVAssetWriterInput)] = []
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4) }
        catch { throw VideoError.writerFailed(error.localizedDescription) }
        let bitrate = min(50_000_000, max(2_000_000,
            Int(Double(output.width * output.height) * fps * 0.2)))
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: output.width,
            AVVideoHeightKey: output.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: Int(fps * 2),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ])
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw VideoError.writerFailed("video input") }
        writer.add(videoInput)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: output.width,
                kCVPixelBufferHeightKey as String: output.height
            ])
        for audioTrack in asset.tracks(withMediaType: .audio) {
            let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            readerOutput.alwaysCopiesSampleData = false
            let hint = audioTrack.formatDescriptions.first as! CMFormatDescription?
            let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil,
                                                 sourceFormatHint: hint)
            writerInput.expectsMediaDataInRealTime = false
            guard reader.canAdd(readerOutput), writer.canAdd(writerInput) else {
                throw VideoError.writerFailed("audio track could not be copied; stopping so audio is not silently lost")
            }
            reader.add(readerOutput)
            writer.add(writerInput)
            audioPairs.append((readerOutput, writerInput))
        }

        guard reader.startReading() else {
            throw VideoError.readerFailed(reader.error?.localizedDescription ?? "start")
        }
        guard writer.startWriting() else {
            throw VideoError.writerFailed(writer.error?.localizedDescription ?? "start")
        }
        writer.startSession(atSourceTime: .zero)

        // Audio copy thread(s) run beside frame processing (hybrid).
        let audioGroup = DispatchGroup()
        for (readerOutput, writerInput) in audioPairs {
            audioGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                while let sample = readerOutput.copyNextSampleBuffer() {
                    while !writerInput.isReadyForMoreMediaData {
                        if writer.status != .writing { break }
                        Thread.sleep(forTimeInterval: 0.005)
                    }
                    if writer.status != .writing { break }
                    writerInput.append(sample)
                }
                writerInput.markAsFinished()
                audioGroup.leave()
            }
        }

        // Bounded frame queue: hybrid prefetches, off keeps one waiting.
        let capacity = options.hybrid ? 4 : 1
        let queue = FrameQueue(capacity: capacity)
        DispatchQueue.global(qos: .userInitiated).async {
            while let sample = videoOutput.copyNextSampleBuffer() {
                if !queue.push(sample) { break }
            }
            queue.finish()
        }

        var done = 0
        var previousSource: ImageBuffer?
        var previousEnhanced: ImageBuffer?
        var lastKeptPTS = -1.0
        let minInterval = 1.0 / VideoCore.maxFPS
        do {
            while let sample = queue.pop() {
                if isCancelled() { throw ModelError.cancelled }
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                if lastKeptPTS >= 0, pts.seconds - lastKeptPTS < minInterval - 0.001 {
                    continue // cap at 60 fps like Android
                }
                lastKeptPTS = pts.seconds
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let frame = Self.buffer(from: pixelBuffer, transform: videoTrack.preferredTransform)
                // Per-frame pool: a whole video is one background block, so
                // without this the autoreleased Core ML / pixel-buffer
                // objects of every frame pile up until the GPU gives up
                // ("Error computing NN outputs." at frame 6 of 884).
                // Static/duplicate frame: reuse previous result, no AI.
                // Only without temporal stages, whose output depends on
                // frame history by design.
                let reuse = !options.opticalFlow && !options.temporalAI
                    && !options.denoise && !options.motionAdaptive
                    && previousSource.map { VideoCore.isNearDuplicate(frame, $0) } == true
                    ? previousEnhanced : nil
                let enhanced = try reuse ?? autoreleasepool {
                    try enhanceFrame(
                        frame, options: options,
                        outputWidth: output.width, outputHeight: output.height,
                        previousSource: previousSource, previousEnhanced: previousEnhanced,
                        isCancelled: isCancelled)
                }
                previousSource = frame
                previousEnhanced = enhanced
                while !videoInput.isReadyForMoreMediaData {
                    if writer.status != .writing {
                        throw VideoError.writerFailed(writer.error?.localizedDescription ?? "not ready")
                    }
                    Thread.sleep(forTimeInterval: 0.005)
                }
                let appended = try autoreleasepool { () throws -> Bool in
                    let outBuffer = try Self.pixelBuffer(from: enhanced, pool: adaptor.pixelBufferPool)
                    return adaptor.append(outBuffer, withPresentationTime: pts)
                }
                guard appended else {
                    throw VideoError.writerFailed(writer.error?.localizedDescription ?? "append")
                }
                done += 1
                progress(done, totalFrames, "frames")
            }
        } catch {
            queue.abort()
            reader.cancelReading()
            writer.cancelWriting()
            audioGroup.wait()
            throw error
        }
        queue.abort()
        videoInput.markAsFinished()
        audioGroup.wait()
        if done == 0 {
            writer.cancelWriting()
            throw VideoError.noFrames
        }
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        semaphore.wait()
        guard writer.status == .completed else {
            throw VideoError.writerFailed(writer.error?.localizedDescription ?? "finish")
        }
        progress(totalFrames, totalFrames, "frames")
    }

    static func displaySize(_ track: AVAssetTrack) -> (width: Int, height: Int) {
        let rect = CGRect(origin: .zero, size: track.naturalSize)
            .applying(track.preferredTransform)
        return (max(2, Int(abs(rect.width).rounded())),
                max(2, Int(abs(rect.height).rounded())))
    }

    static func buffer(from pixelBuffer: CVPixelBuffer, transform: CGAffineTransform) -> ImageBuffer {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return ImageBuffer(width: max(1, width), height: max(1, height))
        }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let src = x * 4, dst = (y * width + x) * 4
                pixels[dst] = row[src + 2]     // BGRA -> RGBA
                pixels[dst + 1] = row[src + 1]
                pixels[dst + 2] = row[src]
                pixels[dst + 3] = 255
            }
        }
        let raw = ImageBuffer(width: width, height: height, pixels: pixels)
        return rotated(raw, transform: transform)
    }

    static func rotated(_ image: ImageBuffer, transform: CGAffineTransform) -> ImageBuffer {
        let angle = atan2(transform.b, transform.a) * 180 / Double.pi
        let normalized = Int((angle + 360).truncatingRemainder(dividingBy: 360).rounded())
        if normalized == 0 { return image }
        let swap = normalized == 90 || normalized == 270
        let outW = swap ? image.height : image.width
        let outH = swap ? image.width : image.height
        var pixels = [UInt8](repeating: 255, count: outW * outH * 4)
        for y in 0..<image.height {
            for x in 0..<image.width {
                let dx: Int, dy: Int
                switch normalized {
                case 90: dx = image.height - 1 - y; dy = x
                case 180: dx = image.width - 1 - x; dy = image.height - 1 - y
                case 270: dx = y; dy = image.width - 1 - x
                default: dx = x; dy = y
                }
                let src = (y * image.width + x) * 4
                let dst = (dy * outW + dx) * 4
                for c in 0..<4 { pixels[dst + c] = image.pixels[src + c] }
            }
        }
        return ImageBuffer(width: outW, height: outH, pixels: pixels)
    }

    static func pixelBuffer(from image: ImageBuffer, pool: CVPixelBufferPool?) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool = pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(nil, image.width, image.height,
                                kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let pixelBuffer = buffer else {
            throw VideoError.writerFailed("pixel buffer")
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw VideoError.writerFailed("pixel buffer address")
        }
        for y in 0..<image.height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<image.width {
                let src = (y * image.width + x) * 4, dst = x * 4
                row[dst] = image.pixels[src + 2]
                row[dst + 1] = image.pixels[src + 1]
                row[dst + 2] = image.pixels[src]
                row[dst + 3] = 255
            }
        }
        return pixelBuffer
    }
}

/// Bounded blocking queue between decoder thread and AI processing.
final class FrameQueue {
    private let condition = NSCondition()
    private var items: [CMSampleBuffer] = []
    private var finished = false
    private var aborted = false
    private let capacity: Int
    init(capacity: Int) { self.capacity = max(1, capacity) }
    func push(_ item: CMSampleBuffer) -> Bool {
        condition.lock()
        while items.count >= capacity && !aborted { condition.wait() }
        if aborted { condition.unlock(); return false }
        items.append(item)
        condition.signal()
        condition.unlock()
        return true
    }
    func pop() -> CMSampleBuffer? {
        condition.lock()
        while items.isEmpty && !finished && !aborted { condition.wait() }
        if items.isEmpty { condition.unlock(); return nil }
        let item = items.removeFirst()
        condition.signal()
        condition.unlock()
        return item
    }
    func finish() {
        condition.lock(); finished = true; condition.broadcast(); condition.unlock()
    }
    func abort() {
        condition.lock(); aborted = true; condition.broadcast(); condition.unlock()
    }
}
