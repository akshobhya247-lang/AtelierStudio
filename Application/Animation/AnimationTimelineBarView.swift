import SwiftUI

public struct AnimationTimelineBarView: View {
    @ObservedObject public var animation: AnimationAssistEngine
    @ObservedObject public var document: ArtworkDocument
    public let renderer: TiledCanvasRenderer
    public let onExportURL: (URL) -> Void

    public init(
        animation: AnimationAssistEngine,
        document: ArtworkDocument,
        renderer: TiledCanvasRenderer,
        onExportURL: @escaping (URL) -> Void
    ) {
        self.animation = animation
        self.document = document
        self.renderer = renderer
        self.onExportURL = onExportURL
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button {
                animation.togglePlayback(document: document)
            } label: {
                Image(systemName: animation.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 38, height: 38)
                    .background(StudioTheme.accentBlue)
                    .foregroundStyle(.white)
                    .clipShape(Circle())
            }

            Menu {
                Picker("Mode", selection: $animation.playbackMode) {
                    ForEach(AnimationPlaybackMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                Stepper("FPS: \(Int(animation.fps))", value: $animation.fps, in: 1...60, step: 1)
                Stepper("Onion Skin Frames: \(animation.onionSkinFrames)", value: $animation.onionSkinFrames, in: 0...5)
                Divider()
                Button("Export Animated GIF") {
                    if let url = animation.exportAnimatedGIF(document: document, renderer: renderer) {
                        onExportURL(url)
                    }
                }
                Button("Export Animated PNG") {
                    if let url = animation.exportAnimatedPNG(document: document, renderer: renderer) {
                        onExportURL(url)
                    }
                }
                Button("Export MP4 Video") {
                    animation.exportMP4(document: document, renderer: renderer) { url in
                        if let url { onExportURL(url) }
                    }
                }
                Button("Export Sprite Sheet") {
                    if let url = animation.exportSpriteSheetPNG(document: document, renderer: renderer) {
                        onExportURL(url)
                    }
                }
            } label: {
                Label("\(Int(animation.fps)) FPS", systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioTheme.panelElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(document.layerStack.layers.enumerated()), id: \.element.id) { idx, layer in
                        Button {
                            animation.selectFrame(index: idx, document: document)
                        } label: {
                            VStack(spacing: 2) {
                                Text("F\(idx + 1)")
                                    .font(.caption.bold())
                                Text(layer.name)
                                    .font(.system(size: 9))
                                    .lineLimit(1)
                            }
                            .frame(width: 58, height: 42)
                            .background(animation.currentFrameIndex == idx ? StudioTheme.accentBlue : StudioTheme.panelSecondary)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }

            Button {
                document.addLayerWithUndo(name: "Frame \(document.layerStack.layers.count + 1)")
                animation.selectFrame(index: document.layerStack.layers.count - 1, document: document)
            } label: {
                Label("Add Frame", systemImage: "plus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioTheme.panelElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(StudioTheme.panelPrimary.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(StudioTheme.borderSubtle))
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
    }
}
