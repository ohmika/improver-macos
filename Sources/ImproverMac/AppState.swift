import AppKit
import Foundation
import ImproverCore

final class CancelToken {
    private let lock = NSLock()
    private var cancelled = false
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
}

struct BatchItem: Identifiable {
    let id = UUID()
    let url: URL
    var status: String = ""
}

/// Photo state and job running, mirroring Android defaults:
/// x4plus model, Automatic execution, AI size 512, faces off,
/// detail 85%, sharpness 25%, expand +25%, auto-save JPEG to
/// Downloads/Improver.
final class AppState: ObservableObject {
    @Published var sourceImage: NSImage?
    @Published var restoredImage: NSImage?
    @Published var expandedImage: NSImage?
    @Published var sourceName: String = ""
    @Published var sourceInfo: String = ""
    @Published var analysisText: String = ""
    @Published var batchItems: [BatchItem] = []
    @Published var isProcessing: Bool = false
    @Published var progressDone: Int = 0
    @Published var progressTotal: Int = 0
    @Published var progressLabel: String = ""
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    @Published var selectedModelID: PhotoModelID = .x4plus
    @Published var execution: ExecutionChoice = .automatic
    @Published var aiSize: Int = 512
    @Published var enhanceFaces: Bool = UserDefaults.standard.bool(forKey: "enhanceFaces")
    @Published var detailPercent: Double = {
        let value = UserDefaults.standard.object(forKey: "detailPercent") as? Double
        return value ?? 85
    }()
    @Published var sharpnessPercent: Double = {
        let value = UserDefaults.standard.object(forKey: "sharpnessPercent") as? Double
        return value ?? 25
    }()
    @Published var autoModelPerPhoto: Bool = false
    @Published var expandChoice: ExpandChoice = .plus25

    private var sourceBuffer: ImageBuffer?
    private var restoredBuffer: ImageBuffer?
    private var sourceURL: URL?
    private let pipeline = PhotoPipeline()
    private var cancelToken: CancelToken?

    var hasPhoto: Bool { sourceBuffer != nil }
    var hasBatch: Bool { batchItems.count > 1 }
    var canRun: Bool { !isProcessing && (hasPhoto || !batchItems.isEmpty) }

    func persistOptions() {
        UserDefaults.standard.set(enhanceFaces, forKey: "enhanceFaces")
        UserDefaults.standard.set(detailPercent, forKey: "detailPercent")
        UserDefaults.standard.set(sharpnessPercent, forKey: "sharpnessPercent")
    }

    func open(urls: [URL]) {
        if isProcessing || urls.isEmpty { return }
        let unique = Array(NSOrderedSet(array: urls)) as? [URL] ?? urls
        if unique.count == 1 {
            batchItems = []
            openSingle(url: unique[0])
        } else {
            batchItems = Array(unique.prefix(100)).map { BatchItem(url: $0) }
            openSingle(url: unique[0])
        }
    }

    private func openSingle(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            var buffer = try PhotoIO.load(url: url)
            buffer = ImageOps.cappedLongSide(buffer, maxLongSide: 2048)
            sourceBuffer = buffer
            sourceURL = url
            restoredBuffer = nil
            sourceImage = PhotoIO.nsImage(from: buffer)
            restoredImage = nil
            expandedImage = nil
            sourceName = url.lastPathComponent
            sourceInfo = "\(buffer.width)×\(buffer.height)"
            let metrics = ImageOps.metrics(buffer)
            analysisText = String(
                format: "detail %.2f · noise %.2f · clipping %.0f%% · tonal range %.2f",
                metrics.detail, metrics.noise, metrics.clipping * 100, metrics.tonalRange)
            errorMessage = nil
            statusMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeBatchItem(_ item: BatchItem) {
        batchItems.removeAll { $0.id == item.id }
    }

    func moveBatchItem(_ item: BatchItem, offset: Int) {
        guard let index = batchItems.firstIndex(where: { $0.id == item.id }) else { return }
        let target = index + offset
        guard target >= 0 && target < batchItems.count else { return }
        batchItems.swapAt(index, target)
    }

    func clearBatch() { batchItems = [] }
    func cancel() { cancelToken?.cancel() }

    private func options(batchCount: Int, model: PhotoModel? = nil) -> RestoreOptions {
        RestoreOptions(model: model ?? PhotoModels.model(selectedModelID),
                       execution: execution, aiSize: aiSize,
                       enhanceFaces: enhanceFaces,
                       detailPercent: detailPercent,
                       sharpnessPercent: sharpnessPercent,
                       batchCount: batchCount)
    }

    /// Auto model per photo (batch only): small/clean photos get Compact,
    /// detailed photos Quality, otherwise the selected model. Only
    /// installed models are considered, like Android.
    private func autoModel(for buffer: ImageBuffer) -> PhotoModel {
        let metrics = ImageOps.metrics(buffer)
        let candidate: PhotoModelID = metrics.detail > 0.08 ? .x4plusQuality : .x4v3
        let model = PhotoModels.model(candidate)
        return PhotoModels.isInstalled(model) ? model : PhotoModels.model(selectedModelID)
    }

    func restore(strings: Strings) {
        guard let source = sourceBuffer, !isProcessing else { return }
        runJob(strings: strings) { token, progress in
            let result = try self.pipeline.restore(
                source: source, options: self.options(batchCount: 1),
                progress: progress, isCancelled: { token.isCancelled })
            try self.autoSave(result, sourceName: self.sourceName, suffix: "restored")
            DispatchQueue.main.async {
                self.restoredBuffer = result
                self.restoredImage = PhotoIO.nsImage(from: result)
            }
        }
    }

    func expand(strings: Strings) {
        guard let source = restoredBuffer ?? sourceBuffer, !isProcessing else { return }
        runJob(strings: strings) { token, progress in
            let result = try self.pipeline.expand(
                source: source, choice: self.expandChoice, execution: self.execution,
                batchCount: 1, progress: progress, isCancelled: { token.isCancelled })
            try self.autoSave(result, sourceName: self.sourceName, suffix: "expanded")
            DispatchQueue.main.async {
                self.expandedImage = PhotoIO.nsImage(from: result)
            }
        }
    }

    enum BatchAction { case restore, expand, both }

    func runBatch(action: BatchAction, strings: Strings) {
        guard !batchItems.isEmpty, !isProcessing else { return }
        let items = batchItems
        runJob(strings: strings) { token, progress in
            for (index, item) in items.enumerated() {
                if token.isCancelled { throw ModelError.cancelled }
                DispatchQueue.main.async {
                    self.progressLabel = strings.batchProgress(index + 1, items.count)
                }
                do {
                    let accessed = item.url.startAccessingSecurityScopedResource()
                    defer { if accessed { item.url.stopAccessingSecurityScopedResource() } }
                    var buffer = try PhotoIO.load(url: item.url)
                    buffer = ImageOps.cappedLongSide(buffer, maxLongSide: 2048)
                    var result = buffer
                    var suffix = "expanded"
                    if action == .restore || action == .both {
                        let model = self.autoModelPerPhoto
                            ? self.autoModel(for: buffer) : nil
                        result = try self.pipeline.restore(
                            source: buffer,
                            options: self.options(batchCount: items.count, model: model),
                            progress: progress, isCancelled: { token.isCancelled })
                        suffix = "restored"
                    }
                    if action == .expand || action == .both {
                        result = try self.pipeline.expand(
                            source: result, choice: self.expandChoice,
                            execution: self.execution, batchCount: items.count,
                            progress: progress, isCancelled: { token.isCancelled })
                        suffix = action == .both ? "restored_expanded" : "expanded"
                    }
                    try self.autoSave(result, sourceName: item.url.lastPathComponent,
                                      suffix: suffix)
                    self.setBatchStatus(item, strings.done)
                } catch ModelError.cancelled {
                    throw ModelError.cancelled
                } catch {
                    // One failed photo does not stop the batch (Android).
                    self.setBatchStatus(item, error.localizedDescription)
                }
            }
        }
    }

    private func setBatchStatus(_ item: BatchItem, _ status: String) {
        DispatchQueue.main.async {
            if let index = self.batchItems.firstIndex(where: { $0.id == item.id }) {
                self.batchItems[index].status = status
            }
        }
    }

    private func runJob(strings: Strings,
                        work: @escaping (CancelToken,
                                         @escaping (Int, Int, String) -> Void) throws -> Void) {
        persistOptions()
        let token = CancelToken()
        cancelToken = token
        isProcessing = true
        progressDone = 0
        progressTotal = 0
        progressLabel = ""
        errorMessage = nil
        statusMessage = nil
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Improver photo processing")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { ProcessInfo.processInfo.endActivity(activity) }
            guard let self = self else { return }
            do {
                try work(token) { done, total, stage in
                    DispatchQueue.main.async {
                        self.progressDone = done
                        self.progressTotal = total
                        self.progressLabel = stage == "tiles"
                            ? strings.tileProgress(done, total) : stage
                    }
                }
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.statusMessage = strings.savedTo
                }
            } catch ModelError.cancelled {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.statusMessage = nil
                }
            } catch {
                DispatchQueue.main.async {
                    self.isProcessing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// Android saves automatically as JPEG quality 95 to Download/Improver;
    /// macOS equivalent is ~/Downloads/Improver.
    func autoSave(_ buffer: ImageBuffer, sourceName: String, suffix: String) throws {
        let downloads = FileManager.default.urls(for: .downloadsDirectory,
                                                 in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads")
        let directory = downloads.appendingPathComponent("Improver")
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let base = (sourceName as NSString).deletingPathExtension
        let millis = Int(Date().timeIntervalSince1970 * 1000)
        var url = directory.appendingPathComponent("\(base)_\(suffix)_\(millis).jpg")
        var counter = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base)_\(suffix)_\(millis)_\(counter).jpg")
            counter += 1
        }
        try PhotoIO.saveJPEG95(buffer, to: url)
    }
}
