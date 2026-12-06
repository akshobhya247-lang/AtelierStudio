import Foundation
import Combine
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@preconcurrency import AVFoundation
import UIKit

public enum AnimationPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case loop = "Loop"
    case pingPong = "Ping-Pong"
    case oneShot = "One-Shot"
    public var id: String { rawValue }
}

public struct AnimationFrameSettings: Codable, Equatable, Sendable {
    public var holdCount: Int = 1
    public var isBackground: Bool = false
    public var isForeground: Bool = false

    public init(holdCount: Int = 1, isBackground: Bool = false, isForeground: Bool = false) {
        self.holdCount = max(1, holdCount)
        self.isBackground = isBackground
        self.isForeground = isForeground
    }
}

@MainActor
public final class AnimationAssistEngine: ObservableObject {
    @Published public var isEnabled: Bool = false
    @Published public var isPlaying: Bool = false
    @Published public var fps: Double = 12.0
    @Published public var playbackMode: AnimationPlaybackMode = .loop
    @Published public var currentFrameIndex: Int = 0
    @Published public var onionSkinFrames: Int = 2
    @Published public var onionSkinOpacity: Double = 0.35
    @Published public var frameSettingsByLayerID: [UUID: AnimationFrameSettings] = [:]

    private var playbackTimer: Timer?
    private var pingPongDirection: Int = 1

    public init() {}

    public func togglePlayback(document: ArtworkDocument) {
        if isPlaying {
            stopPlayback()
        } else {
            startPlayback(document: document)
        }
    }

    public func startPlayback(document: ArtworkDocument) {
        stopPlayback()
        let frames = document.layerStack.layers
        guard frames.count > 1 else { return }
        isPlaying = true
        let interval = 1.0 / max(1.0, fps)
        playbackTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self, weak document] _ in
            Task { @MainActor [weak self, weak document] in
                guard let self, let document else { return }
                self.advanceFrame(document: document)
            }
        }
    }

    public func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        isPlaying = false
    }

    public func selectFrame(index: Int, document: ArtworkDocument) {
        let layers = document.layerStack.layers
        guard layers.indices.contains(index) else { return }
        currentFrameIndex = index
        let activeID = layers[index].id
        document.layerStack.activeLayerID = activeID

        // Update visibility for frame-by-frame preview + background/foreground pinned layers
        for i in layers.indices {
            let id = layers[i].id
            let cfg = frameSettingsByLayerID[id] ?? AnimationFrameSettings()
            let visible = (i == index) || cfg.isBackground || cfg.isForeground
            document.layerStack.setVisibility(id: id, isVisible: visible)
        }
    }

    private func advanceFrame(document: ArtworkDocument) {
        let count = document.layerStack.layers.count
        guard count > 0 else { return }
        var next = currentFrameIndex
        switch playbackMode {
        case .loop:
            next = (currentFrameIndex + 1) % count
        case .pingPong:
            if currentFrameIndex + pingPongDirection >= count || currentFrameIndex + pingPongDirection < 0 {
                pingPongDirection *= -1
            }
            next = max(0, min(count - 1, currentFrameIndex + pingPongDirection))
        case .oneShot:
            if currentFrameIndex + 1 < count {
                next = currentFrameIndex + 1
            } else {
                stopPlayback()
                return
            }
        }
        selectFrame(index: next, document: document)
    }

    // MARK: - Frame Export (Animated GIF, Animated PNG, Sprite Sheet, MP4)

    public func renderFrameImages(document: ArtworkDocument, renderer: TiledCanvasRenderer) -> [CGImage] {
        let savedVisibility = document.layerStack.layers.map { ($0.id, $0.isVisible) }
        var images: [CGImage] = []

        for idx in document.layerStack.layers.indices {
            let layer = document.layerStack.layers[idx]
            let cfg = frameSettingsByLayerID[layer.id] ?? AnimationFrameSettings()
            if cfg.isBackground || cfg.isForeground { continue }

            for j in document.layerStack.layers.indices {
                let other = document.layerStack.layers[j]
                let otherCfg = frameSettingsByLayerID[other.id] ?? AnimationFrameSettings()
                document.layerStack.setVisibility(id: other.id, isVisible: j == idx || otherCfg.isBackground || otherCfg.isForeground)
            }
            renderer.invalidateAllCompositeTiles()
            if let img = renderer.renderFlattenedCGImage() {
                for _ in 0..<cfg.holdCount {
                    images.append(img)
                }
            }
        }

        for (id, wasVisible) in savedVisibility {
            document.layerStack.setVisibility(id: id, isVisible: wasVisible)
        }
        renderer.invalidateAllCompositeTiles()
        return images
    }

    public func exportAnimatedGIF(document: ArtworkDocument, renderer: TiledCanvasRenderer) -> URL? {
        let frames = renderFrameImages(document: document, renderer: renderer)
        guard !frames.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(document.title).gif")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            return nil
        }

        let fileProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, fileProps)

        let frameDelay = 1.0 / max(1.0, fps)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameDelay]] as CFDictionary
        for img in frames {
            CGImageDestinationAddImage(dest, img, frameProps)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return url
    }

    public func exportAnimatedPNG(document: ArtworkDocument, renderer: TiledCanvasRenderer) -> URL? {
        let frames = renderFrameImages(document: document, renderer: renderer)
        guard !frames.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(document.title).apng")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, frames.count, nil) else {
            return nil
        }

        let fileProps = [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, fileProps)

        let frameDelay = 1.0 / max(1.0, fps)
        let frameProps = [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: frameDelay]] as CFDictionary
        for img in frames {
            CGImageDestinationAddImage(dest, img, frameProps)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return url
    }

    public func exportSpriteSheetPNG(document: ArtworkDocument, renderer: TiledCanvasRenderer) -> URL? {
        let frames = renderFrameImages(document: document, renderer: renderer)
        guard let first = frames.first else { return nil }
        let fw = first.width
        let fh = first.height
        let cols = Int(ceil(sqrt(Double(frames.count))))
        let rows = Int(ceil(Double(frames.count) / Double(cols)))

        guard let ctx = CGContext(
            data: nil,
            width: fw * cols,
            height: fh * rows,
            bitsPerComponent: 8,
            bytesPerRow: fw * cols * 4,
            space: document.canvasSpec.colorProfile.cgColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        for (i, frame) in frames.enumerated() {
            let c = i % cols
            let r = i / cols
            let rect = CGRect(x: c * fw, y: (rows - 1 - r) * fh, width: fw, height: fh)
            ctx.draw(frame, in: rect)
        }

        guard let sheet = ctx.makeImage(),
              let pngData = UIImage(cgImage: sheet).pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(document.title)_spritesheet.png")
        try? pngData.write(to: url, options: [.atomic])
        return url
    }

    public func exportMP4(document: ArtworkDocument, renderer: TiledCanvasRenderer, completion: @escaping (URL?) -> Void) {
        let frames = renderFrameImages(document: document, renderer: renderer)
        guard let first = frames.first else {
            completion(nil)
            return
        }
        let width = first.width - (first.width % 2)
        let height = first.height - (first.height % 2)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(document.title).mp4")
        try? FileManager.default.removeItem(at: url)

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            completion(nil)
            return
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )

        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let timescale: Int32 = 600
        let frameDuration = CMTime(value: Int64(Double(timescale) / max(1.0, fps)), timescale: timescale)

        DispatchQueue.global(qos: .userInitiated).async {
            for (idx, cgImg) in frames.enumerated() {
                while !input.isReadyForMoreMediaData {
                    Thread.sleep(forTimeInterval: 0.01)
                }
                if let pb = Self.pixelBuffer(from: cgImg, width: width, height: height) {
                    let pts = CMTimeMultiply(frameDuration, multiplier: Int32(idx))
                    adaptor.append(pb, withPresentationTime: pts)
                }
            }
            input.markAsFinished()
            writer.finishWriting {
                DispatchQueue.main.async {
                    completion(writer.status == .completed ? url : nil)
                }
            }
        }
    }

    nonisolated static func pixelBuffer(from image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32ARGB,
            [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary,
            &pb
        )
        guard status == kCVReturnSuccess, let buffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        if let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) {
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return buffer
    }
}
