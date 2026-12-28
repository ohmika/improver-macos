import Foundation

/// Pure video math mirroring Improver Android 1.1.6 defaults:
/// output scale 2x, AI size automatic, detail 85%, sharpness 25%,
/// max 60 fps, output capped at 8.3 megapixels (4K).
public enum VideoCore {
    public static let maxOutputPixels = 8_300_000
    public static let maxFPS = 60.0

    public static func outputSize(width: Int, height: Int, scale: Int) -> (width: Int, height: Int)? {
        guard width > 0, height > 0, [1, 2, 4].contains(scale) else { return nil }
        let w = width * scale, h = height * scale
        guard w * h <= maxOutputPixels else { return nil }
        return (max(2, w - w % 2), max(2, h - h % 2))
    }

    /// Automatic AI input edge: half the output longest side, clamped
    /// 640...1280, never above the source longest side.
    public static func autoAIEdge(sourceLongest: Int, outputLongest: Int) -> Int {
        min(sourceLongest, min(1280, max(640, outputLongest / 2)))
    }

    public static func effectiveAIEdge(setting: Int, sourceLongest: Int, outputLongest: Int) -> Int {
        setting > 0 ? min(setting, sourceLongest)
                    : autoAIEdge(sourceLongest: sourceLongest, outputLongest: outputLongest)
    }

    /// Mean absolute luminance difference 0...1 between same-size frames.
    public static func frameDifference(_ a: ImageBuffer, _ b: ImageBuffer) -> Double {
        guard a.width == b.width, a.height == b.height else { return 1 }
        var total = 0.0
        let step = max(1, (a.width * a.height) / 4096)
        var count = 0
        var i = 0
        while i < a.width * a.height {
            let index = i * 4
            let la = 0.299 * Double(a.pixels[index]) + 0.587 * Double(a.pixels[index + 1]) + 0.114 * Double(a.pixels[index + 2])
            let lb = 0.299 * Double(b.pixels[index]) + 0.587 * Double(b.pixels[index + 1]) + 0.114 * Double(b.pixels[index + 2])
            total += abs(la - lb) / 255
            count += 1
            i += step
        }
        return count > 0 ? total / Double(count) : 0
    }

    /// Near-identical consecutive frames (static scene / duplicate
    /// frames from frame-rate conversion) can reuse the previous
    /// enhanced frame instead of running the AI model again. The
    /// threshold is a mean luminance change below ~0.4/255, invisible
    /// in practice, and saves most of the work on static shots.
    public static func isNearDuplicate(_ a: ImageBuffer, _ b: ImageBuffer) -> Bool {
        a.width == b.width && a.height == b.height
            && frameDifference(a, b) <= 0.0015
    }

    /// Estimated seconds remaining from elapsed time and progress.
    /// Nil until at least 2 frames are done (estimate too noisy).
    public static func etaSeconds(done: Int, total: Int, elapsed: Double) -> Double? {
        guard done >= 2, total > done, elapsed > 0 else { return nil }
        return elapsed / Double(done) * Double(total - done)
    }

    /// "12s", "3m 05s", "1h 02m" for progress labels.
    public static func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total)s" }
        if total < 3600 { return "\(total / 60)m \(String(format: "%02d", total % 60))s" }
        return "\(total / 3600)h \(String(format: "%02d", (total % 3600) / 60))m"
    }

    /// Motion-adaptive: fast movement slightly reduces AI contribution.
    public static func motionAdaptiveDetail(detailPercent: Double, difference: Double) -> Double {
        let reduction = min(max(difference * 1.5, 0), 0.35)
        return detailPercent * (1 - reduction)
    }

    /// Temporal denoise: blend previous source where brightness matches.
    public static func temporalDenoise(current: ImageBuffer, previous: ImageBuffer?, amount: Double = 0.25) -> ImageBuffer {
        guard let previous = previous, previous.width == current.width,
              previous.height == current.height else { return current }
        var pixels = current.pixels
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let diff = abs(Int(current.pixels[i]) - Int(previous.pixels[i]))
                + abs(Int(current.pixels[i + 1]) - Int(previous.pixels[i + 1]))
                + abs(Int(current.pixels[i + 2]) - Int(previous.pixels[i + 2]))
            if diff < 60 {
                for c in 0..<3 {
                    let mixed = Double(current.pixels[i + c]) * (1 - amount)
                        + Double(previous.pixels[i + c]) * amount
                    pixels[i + c] = UInt8(min(max(mixed.rounded(), 0), 255))
                }
            }
        }
        return ImageBuffer(width: current.width, height: current.height, pixels: pixels)
    }

    /// Temporal AI consistency: small blend of previous enhanced frame,
    /// rejected on scene cuts (large difference).
    public static func temporalBlend(current: ImageBuffer, previous: ImageBuffer?, amount: Double = 0.15) -> ImageBuffer {
        guard let previous = previous, previous.width == current.width,
              previous.height == current.height,
              frameDifference(current, previous) < 0.25 else { return current }
        var pixels = current.pixels
        for i in stride(from: 0, to: pixels.count, by: 4) {
            for c in 0..<3 {
                let mixed = Double(current.pixels[i + c]) * (1 - amount)
                    + Double(previous.pixels[i + c]) * amount
                pixels[i + c] = UInt8(min(max(mixed.rounded(), 0), 255))
            }
        }
        return ImageBuffer(width: current.width, height: current.height, pixels: pixels)
    }
}
