import SwiftUI
import UniformTypeIdentifiers

/// Photo page mirroring Improver Android 1.1.6 order: header (language +
/// theme color), Video | Images tabs, title/intro, optional models,
/// upscaling models, execution, choose photo/batch, analysis, options,
/// actions, output with before/after. Video is a later phase.
struct ContentView: View {
    @StateObject private var state = AppState()
    @StateObject private var videoState = VideoState()
    @AppStorage("appLanguage") private var languageRaw: String = AppLanguage.english.rawValue
    @AppStorage("themeColor") private var themeRaw: String = "lime"
    @State private var isDropTargeted = false
    @State private var compareFraction: CGFloat = 0.5
    @State private var tab: Int = 0 // Android starts on Video

    private var language: AppLanguage { AppLanguage(rawValue: languageRaw) ?? .english }
    private var strings: Strings { Strings(language: language) }
    private var accent: Color { Self.themeColors[themeRaw] ?? Self.themeColors["lime"]! }

    static let themeColors: [String: Color] = [
        "lime": Color(red: 0.72, green: 0.95, blue: 0.29),
        "cyan": Color(red: 0.13, green: 0.83, blue: 0.93),
        "blue": Color(red: 0.23, green: 0.51, blue: 0.96),
        "purple": Color(red: 0.66, green: 0.33, blue: 0.97),
        "pink": Color(red: 0.93, green: 0.28, blue: 0.60),
        "orange": Color(red: 0.98, green: 0.45, blue: 0.09),
        "red": Color(red: 0.94, green: 0.27, blue: 0.27),
        "teal": Color(red: 0.08, green: 0.72, blue: 0.65)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                Picker("", selection: $tab) {
                    Text("Video").tag(0)
                    Text(strings.t("Images", "Afbeeldingen")).tag(1)
                }
                .pickerStyle(SegmentedPickerStyle())
                if tab == 0 {
                    VideoView(state: videoState, strings: strings,
                              language: language, accent: accent)
                } else {
                    photoPage
                }
            }
            .padding(16)
        }
        .frame(minWidth: 860, minHeight: 640)
        .background(Color.black)
        .foregroundColor(.white)
        .accentColor(accent)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url = url { urls.append(url) }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                    let videos = urls.filter { ["mp4","mov","m4v","mkv","webm","avi"].contains($0.pathExtension.lowercased()) }
                    if !videos.isEmpty && videos.count == urls.count {
                        tab = 0
                        videoState.open(urls: urls)
                    } else {
                        state.open(urls: urls)
                    }
                }
            return true
        }
    }

    private var header: some View {
        HStack {
            Text("Improver").font(.title).bold()
            Spacer()
            Picker("", selection: $languageRaw) {
                Text("EN").tag(AppLanguage.english.rawValue)
                Text("NL").tag(AppLanguage.dutch.rawValue)
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(width: 110)
            Menu(strings.themeColor) {
                ForEach(Array(Self.themeColors.keys.sorted()), id: \.self) { name in
                    Button(name.capitalized) { themeRaw = name }
                }
            }
        }
    }

    private func card<Content: View>(_ title: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundColor(accent)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.06, green: 0.07, blue: 0.05))
        .cornerRadius(10)
    }

    private func modelRow(_ model: PhotoModel, selectable: Bool) -> some View {
        HStack {
            if selectable {
                Button(action: { state.selectedModelID = model.id }) {
                    Image(systemName: state.selectedModelID == model.id
                          ? "largecircle.fill.circle" : "circle")
                }
                .buttonStyle(PlainButtonStyle())
            }
            VStack(alignment: .leading) {
                Text(language == .english ? model.titleEN : model.titleNL)
                Text(language == .english ? model.purposeEN : model.purposeNL)
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Text(model.approximateSize).font(.caption).foregroundColor(.secondary)
            Text(PhotoModels.isInstalled(model) ? strings.installed : strings.missing)
                .font(.caption).bold()
                .foregroundColor(PhotoModels.isInstalled(model) ? accent : .red)
        }
    }

    private var photoPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(strings.photoTitle).font(.headline)
            Text(strings.photoIntro).foregroundColor(.secondary)

            card(strings.optionalModels) {
                ForEach(PhotoModels.optional, id: \.id) { model in
                    modelRow(model, selectable: false)
                }
            }
            card(strings.upscaleModels) {
                ForEach(PhotoModels.upscalers, id: \.id) { model in
                    modelRow(model, selectable: true)
                }
            }
            card(strings.execution) {
                ForEach(ExecutionChoice.allCases, id: \.self) { choice in
                    HStack {
                        Button(action: { state.execution = choice }) {
                            Image(systemName: state.execution == choice
                                  ? "largecircle.fill.circle" : "circle")
                        }
                        .buttonStyle(PlainButtonStyle())
                        Text(choice.title(language))
                    }
                }
            }

            HStack {
                Button(strings.choosePhoto) { state.open(urls: FilePicker.pick(types: [.image], multiple: false)) }
                Button(strings.chooseMultiple) { state.open(urls: FilePicker.pick(types: [.image], multiple: true)) }
                if !state.sourceName.isEmpty {
                    Text("\(state.sourceName) · \(state.sourceInfo)")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            if !state.batchItems.isEmpty {
                card(strings.t("Batch", "Batch")) {
                    ForEach(state.batchItems) { item in
                        HStack {
                            Text(item.url.lastPathComponent).font(.caption)
                            Spacer()
                            Text(item.status).font(.caption).foregroundColor(.secondary)
                            Button("↑") { state.moveBatchItem(item, offset: -1) }
                            Button("↓") { state.moveBatchItem(item, offset: 1) }
                            Button(strings.remove) { state.removeBatchItem(item) }
                        }
                    }
                    Button(strings.clear) { state.clearBatch() }
                }
            }

            if state.hasPhoto && !state.hasBatch {
                card(strings.analysis) {
                    Text(state.analysisText).font(.caption)
                }
            }

            if state.hasPhoto || !state.batchItems.isEmpty {
                card(strings.t("Options", "Opties")) {
                    HStack {
                        Text(strings.aiSize)
                        Picker("", selection: $state.aiSize) {
                            ForEach([512, 768, 1024, 1280, 1536], id: \.self) { size in
                                Text("\(size)px").tag(size)
                            }
                        }
                        .pickerStyle(SegmentedPickerStyle())
                    }
                    Toggle(strings.enhanceFaces, isOn: $state.enhanceFaces)
                    HStack {
                        Text("\(strings.detailStrength) \(Int(state.detailPercent))%")
                        Slider(value: $state.detailPercent, in: 0...100)
                    }
                    HStack {
                        Text("\(strings.sharpness) \(Int(state.sharpnessPercent))%")
                        Slider(value: $state.sharpnessPercent, in: 0...100)
                    }
                    if state.hasBatch {
                        Toggle(strings.autoModel, isOn: $state.autoModelPerPhoto)
                    }
                    HStack {
                        Text(strings.expand)
                        Picker("", selection: $state.expandChoice) {
                            ForEach(ExpandChoice.allCases, id: \.self) { choice in
                                Text(choice.label).tag(choice)
                            }
                        }
                        .pickerStyle(SegmentedPickerStyle())
                    }
                }

                HStack {
                    if state.isProcessing {
                        Button(strings.cancel) { state.cancel() }
                    } else if state.hasBatch {
                        Button(strings.batchRestore) { state.runBatch(action: .restore, strings: strings) }
                        Button(strings.batchExpand) { state.runBatch(action: .expand, strings: strings) }
                        Button(strings.batchBoth) { state.runBatch(action: .both, strings: strings) }
                    } else {
                        Button(strings.restore) { state.restore(strings: strings) }
                        Button(strings.expandButton(state.expandChoice.label)) {
                            state.expand(strings: strings)
                        }
                    }
                }
            } else {
                Text(strings.dropHint).foregroundColor(.secondary)
            }

            if state.isProcessing {
                ProgressView(value: Double(state.progressDone),
                             total: Double(max(state.progressTotal, 1)))
                Text(state.progressLabel).font(.caption).foregroundColor(.secondary)
            }
            if let error = state.errorMessage {
                Text(error).foregroundColor(.red)
            }
            if let status = state.statusMessage {
                Text(status).foregroundColor(accent)
            }

            if let source = state.sourceImage, let restored = state.restoredImage {
                compareView(before: source, after: restored)
                    .frame(height: 420)
            } else if let source = state.sourceImage {
                preview(source, label: strings.original)
            }
            if let expanded = state.expandedImage {
                preview(expanded, label: strings.expanded)
            }
        }
    }

    private func preview(_ image: NSImage, label: String) -> some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption).foregroundColor(.secondary)
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: 420)
        }
    }

    private func compareView(before: NSImage, after: NSImage) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Image(nsImage: after)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                Image(nsImage: before)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipShape(Rectangle()
                        .size(width: geometry.size.width * compareFraction,
                              height: geometry.size.height))
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: geometry.size.height)
                    .offset(x: geometry.size.width * compareFraction - 1)
                Text(strings.before).font(.caption).padding(4)
                    .background(Color.black.opacity(0.55)).cornerRadius(4)
                    .offset(x: 8, y: 8)
                Text(strings.after).font(.caption).padding(4)
                    .background(Color.black.opacity(0.55)).cornerRadius(4)
                    .offset(x: geometry.size.width - 64, y: 8)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                if geometry.size.width > 0 {
                    compareFraction = min(max(value.location.x / geometry.size.width, 0), 1)
                }
            })
        }
    }
}
