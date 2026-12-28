import AppKit
import Foundation
import ImproverCore

enum VideoAcceleration: String, CaseIterable {
    case automatic, cpuPlusGPU, gpuOnly, cpuOnly
    func title(_ language: AppLanguage) -> String {
        switch (self, language) {
        case (.automatic, .english): return "Automatic"
        case (.automatic, .dutch): return "Automatisch"
        case (.cpuPlusGPU, .english): return "CPU + GPU"
        case (.cpuPlusGPU, .dutch): return "CPU + GPU"
        case (.gpuOnly, .english): return "GPU only"
        case (.gpuOnly, .dutch): return "Alleen GPU"
        case (.cpuOnly, .english): return "CPU only"
        case (.cpuOnly, .dutch): return "Alleen CPU"
        }
    }
    var execution: ExecutionChoice {
        switch self {
        case .automatic: return .automatic
        case .cpuPlusGPU: return .cpuPlusGPU
        case .gpuOnly: return .gpuOnly
        case .cpuOnly: return .cpuOnly
        }
    }
}

/// Video state mirroring Android 1.1.6 defaults: auto model on
/// (Compact), scale 2x, AI size automatic, detail 85, sharpness 25,
/// hybrid on, optional temporal stages off.
final class VideoState: ObservableObject {
    @Published var autoModel: Bool = true
    @Published var selectedModelID: PhotoModelID = .x4v3
    @Published var inputURL: URL?
    @Published var batchItems: [BatchItem] = []
    @Published var outputScale: Int = 2
    @Published var aiMaxEdge: Int = 0
    @Published var detailPercent: Double = 85
    @Published var sharpnessPercent: Double = 25
    @Published var execution: ExecutionChoice = .automatic
    @Published var acceleration: VideoAcceleration = .automatic
    @Published var hybrid: Bool = true
    @Published var opticalFlow: Bool = false
    @Published var temporalAI: Bool = false
    @Published var denoise: Bool = false
    @Published var motionAdaptive: Bool = false

    @Published var isProcessing = false
    @Published var isPreviewing = false
    @Published var progressDone = 0
    @Published var progressTotal = 0
    @Published var statusMessage: String?
    @Published var errorMessage: String?
    @Published var previewOriginal: NSImage?
    @Published var previewEnhanced: NSImage?

    private let pipeline = VideoPipeline()
    private var cancelToken: CancelToken?
    var busy: Bool { isProcessing || isPreviewing }

    func open(urls: [URL]) {
        if busy || urls.isEmpty { return }
        let unique = Array(NSOrderedSet(array: urls)) as? [URL] ?? urls
        if unique.count == 1 {
            batchItems = []
            inputURL = unique[0]
        } else {
            batchItems = Array(unique.prefix(100)).map { BatchItem(url: $0) }
            inputURL = unique[0]
        }
        previewOriginal = nil
        previewEnhanced = nil
        errorMessage = nil
        statusMessage = nil
    }

    func removeBatchItem(_ item: BatchItem) { batchItems.removeAll { $0.id == item.id } }
    func clearBatch() { batchItems = [] }
    func cancel() { cancelToken?.cancel() }

    private func makeOptions() -> VideoOptions {
        VideoOptions(
            model: PhotoModels.model(autoModel ? .x4v3 : selectedModelID),
            execution: acceleration == .automatic ? execution : acceleration.execution,
            outputScale: outputScale, aiMaxEdge: aiMaxEdge,
            detailPercent: detailPercent, sharpnessPercent: sharpnessPercent,
            hybrid: hybrid, opticalFlow: opticalFlow,
            temporalAI: temporalAI, denoise: denoise,
            motionAdaptive: motionAdaptive)
    }

    func createPreview(strings: Strings) {
        guard let url = inputURL, !busy else { return }
        let token = CancelToken(); cancelToken = token
        isPreviewing = true; errorMessage = nil
        let options = makeOptions()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let result = try self.pipeline.preview(
                    url: url, options: options, isCancelled: { token.isCancelled })
                DispatchQueue.main.async {
                    self.previewOriginal = PhotoIO.nsImage(from: result.original)
                    self.previewEnhanced = PhotoIO.nsImage(from: result.enhanced)
                    self.isPreviewing = false
                }
            } catch ModelError.cancelled {
                DispatchQueue.main.async { self.isPreviewing = false }
            } catch {
                DispatchQueue.main.async {
                    self.isPreviewing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func start(strings: Strings) {
        let urls = batchItems.isEmpty ? (inputURL.map { [$0] } ?? []) : batchItems.map { $0.url }
        guard !urls.isEmpty, !busy else { return }
        let token = CancelToken(); cancelToken = token
        isProcessing = true; errorMessage = nil; statusMessage = nil
        progressDone = 0; progressTotal = 0
        let options = makeOptions()
        // Long AI runs must not be paused by idle sleep / App Nap.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Improver video processing")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else {
                ProcessInfo.processInfo.endActivity(activity); return
            }
            defer { ProcessInfo.processInfo.endActivity(activity) }
            var failures: [String] = []
            for (index, url) in urls.enumerated() {
                if token.isCancelled { break }
                do {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let output = try Self.outputURL(for: url)
                    let started = Date()
                    let temp = output.appendingPathExtension("partial.mp4")
                    try? FileManager.default.removeItem(at: temp)
                    do {
                        try self.pipeline.process(
                            url: url, options: options, outputURL: temp,
                            progress: { done, total, _ in
                                DispatchQueue.main.async {
                                    self.progressDone = done
                                    self.progressTotal = total
                                    let eta = VideoCore.etaSeconds(
                                        done: done, total: total,
                                        elapsed: Date().timeIntervalSince(started))
                                        .map(VideoCore.formatDuration)
                                    self.statusMessage = urls.count > 1
                                        ? strings.videoBatchProgress(index + 1, urls.count, done, total)
                                        : strings.videoFrameProgress(done, total, eta: eta)
                                }
                            },
                            isCancelled: { token.isCancelled })
                        try FileManager.default.moveItem(at: temp, to: output)
                    } catch {
                        try? FileManager.default.removeItem(at: temp)
                        throw error
                    }
                    self.setBatchStatus(url, strings.done)
                } catch ModelError.cancelled {
                    break
                } catch {
                    failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    self.setBatchStatus(url, error.localizedDescription)
                    if urls.count == 1 { break }
                }
            }
            DispatchQueue.main.async {
                self.isProcessing = false
                if token.isCancelled {
                    self.statusMessage = strings.videoCancelled
                } else if failures.isEmpty {
                    self.statusMessage = strings.videoSaved
                } else {
                    self.errorMessage = failures.joined(separator: "\n")
                }
            }
        }
    }

    private func setBatchStatus(_ url: URL, _ status: String) {
        DispatchQueue.main.async {
            if let index = self.batchItems.firstIndex(where: { $0.url == url }) {
                self.batchItems[index].status = status
            }
        }
    }

    static func outputURL(for input: URL) throws -> URL {
        let downloads = FileManager.default.urls(for: .downloadsDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads")
        let directory = downloads.appendingPathComponent("Improver")
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let base = input.deletingPathExtension().lastPathComponent
        let millis = Int(Date().timeIntervalSince1970 * 1000)
        var url = directory.appendingPathComponent("\(base)_enhanced_\(millis).mp4")
        var counter = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base)_enhanced_\(millis)_\(counter).mp4")
            counter += 1
        }
        return url
    }
}
