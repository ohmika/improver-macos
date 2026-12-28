import SwiftUI
import UniformTypeIdentifiers

/// Video page in Android 1.1.6 order: model, input & batch,
/// enhancement settings, processing.
struct VideoView: View {
    @ObservedObject var state: VideoState
    let strings: Strings
    let language: AppLanguage
    let accent: Color
    @State private var compareFraction: CGFloat = 0.5

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(strings.videoTitle).font(.headline)
            Text(strings.videoIntro).foregroundColor(.secondary)

            card(strings.videoModel) {
                Toggle(strings.autoVideoModel, isOn: $state.autoModel)
                    .disabled(state.busy)
                if !state.autoModel {
                    ForEach(PhotoModels.upscalers, id: \.id) { model in
                        HStack {
                            Button(action: { state.selectedModelID = model.id }) {
                                Image(systemName: state.selectedModelID == model.id
                                      ? "largecircle.fill.circle" : "circle")
                            }
                            .buttonStyle(PlainButtonStyle())
                            .disabled(state.busy)
                            Text(language == .english ? model.titleEN : model.titleNL)
                            Spacer()
                            Text(PhotoModels.isInstalled(model) ? strings.installed : strings.missing)
                                .font(.caption).bold()
                                .foregroundColor(PhotoModels.isInstalled(model) ? accent : .red)
                        }
                    }
                }
            }

            card(strings.chooseVideoSection) {
                Button(strings.chooseVideo) { state.open(urls: FilePicker.pick(types: [.movie, .video, .mpeg4Movie, .quickTimeMovie], multiple: false)) }
                    .disabled(state.busy)
                Text(state.inputURL?.lastPathComponent ?? strings.noVideo)
                    .font(.caption).foregroundColor(.secondary)
                Text(strings.videoOutputFolder).font(.caption).foregroundColor(.secondary)
                Button(strings.chooseBatchVideos) { state.open(urls: FilePicker.pick(types: [.movie, .video, .mpeg4Movie, .quickTimeMovie], multiple: true)) }
                    .disabled(state.busy)
                ForEach(Array(state.batchItems.enumerated()), id: \.element.id) { index, item in
                    HStack {
                        Text("\(index + 1). \(item.url.lastPathComponent)").font(.caption)
                        Spacer()
                        Text(item.status).font(.caption).foregroundColor(.secondary)
                        Button(strings.remove) { state.removeBatchItem(item) }
                            .disabled(state.busy)
                    }
                }
                if !state.batchItems.isEmpty {
                    HStack {
                        Button(strings.batchProcess) { state.start(strings: strings) }
                            .disabled(state.busy)
                        Button(strings.clear) { state.clearBatch() }
                            .disabled(state.busy)
                    }
                }
            }

            card(strings.enhancementSettings) {
                Text(strings.outputResolution).foregroundColor(accent)
                Picker("", selection: $state.outputScale) {
                    Text(strings.scaleOriginal).tag(1)
                    Text("2×").tag(2)
                    Text("4×").tag(4)
                }
                .pickerStyle(SegmentedPickerStyle())
                .disabled(state.busy)
                HStack {
                    Text(strings.aiInputQuality)
                    Picker("", selection: $state.aiMaxEdge) {
                        ForEach([0, 320, 480, 640, 960, 1280], id: \.self) { edge in
                            Text(strings.aiSizeLabel(edge)).tag(edge)
                        }
                    }
                    .disabled(state.busy)
                }
                HStack {
                    Text("\(strings.detailStrength) \(Int(state.detailPercent))%")
                    Slider(value: $state.detailPercent, in: 0...100).disabled(state.busy)
                }
                HStack {
                    Text("\(strings.sharpness) \(Int(state.sharpnessPercent))%")
                    Slider(value: $state.sharpnessPercent, in: 0...100).disabled(state.busy)
                }
                Button(strings.previewCompare) { state.createPreview(strings: strings) }
                    .disabled(state.busy || state.inputURL == nil)
                if state.isPreviewing { ProgressView() }
                if let before = state.previewOriginal, let after = state.previewEnhanced {
                    compareView(before: before, after: after).frame(height: 360)
                }
                HStack {
                    Text(strings.executionMethod)
                    Picker("", selection: $state.execution) {
                        ForEach(ExecutionChoice.allCases, id: \.self) { choice in
                            Text(choice.title(language)).tag(choice)
                        }
                    }
                    .disabled(state.busy)
                }
                Toggle(strings.hybrid, isOn: $state.hybrid).disabled(state.busy)
                HStack {
                    Text(strings.acceleration)
                    Picker("", selection: $state.acceleration) {
                        ForEach(VideoAcceleration.allCases, id: \.self) { mode in
                            Text(mode.title(language)).tag(mode)
                        }
                    }
                    .disabled(state.busy)
                }
                Toggle(strings.opticalFlow, isOn: Binding(
                    get: { state.opticalFlow },
                    set: { value in
                        state.opticalFlow = value
                        if !value { state.temporalAI = false; state.denoise = false }
                    })).disabled(state.busy)
                Toggle(strings.temporalAI, isOn: Binding(
                    get: { state.temporalAI },
                    set: { value in
                        state.temporalAI = value
                        if value { state.opticalFlow = true }
                    })).disabled(state.busy)
                Toggle(strings.denoise, isOn: Binding(
                    get: { state.denoise },
                    set: { value in
                        state.denoise = value
                        if value { state.opticalFlow = true }
                    })).disabled(state.busy)
                Toggle(strings.motionAdaptive, isOn: $state.motionAdaptive)
                    .disabled(state.busy)
            }

            card(strings.processing) {
                Button(strings.startProcessing) { state.start(strings: strings) }
                    .disabled(state.busy || state.inputURL == nil)
                if state.isProcessing {
                    ProgressView(value: Double(state.progressDone),
                                 total: Double(max(state.progressTotal, 1)))
                    Button(strings.stopProcessing) { state.cancel() }
                }
                if let status = state.statusMessage {
                    Text(status).font(.caption).foregroundColor(accent)
                }
                if let error = state.errorMessage {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }
            Text(strings.privacyVideo).font(.caption).foregroundColor(.secondary)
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

    private func compareView(before: NSImage, after: NSImage) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Image(nsImage: after).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                Image(nsImage: before).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipShape(Rectangle().size(
                        width: geometry.size.width * compareFraction,
                        height: geometry.size.height))
                Rectangle().fill(Color.white)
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
