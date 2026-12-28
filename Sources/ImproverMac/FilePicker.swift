import AppKit
import UniformTypeIdentifiers

/// Native open panel instead of SwiftUI fileImporter: with several
/// fileImporter modifiers in one hierarchy (photo single/batch +
/// video single/batch) the buttons silently did nothing on macOS,
/// only drag & drop worked. NSOpenPanel has no such conflict.
enum FilePicker {
    static func pick(types: [UTType], multiple: Bool) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = multiple
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.resolvesAliases = true
        return panel.runModal() == .OK ? panel.urls : []
    }
}
