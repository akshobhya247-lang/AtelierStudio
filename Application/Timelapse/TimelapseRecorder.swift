import Foundation
import Combine
import CoreGraphics
import ImageIO
import AVFoundation

/// Captures stroke-commit keyframes incrementally (without screen recording) and encodes MP4 time-lapse videos.
@MainActor
public final class TimelapseRecorder: ObservableObject {
    @Published public var isRecordingEnabled: Bool = true
    @Published public var isPaused: Bool = false
    @Published public private(set) var capturedFrameCount: Int = 0

    private var frameFiles: [URL] = []
    private let storageDirectory: URL

    public init(documentID: UUID) {
        self.storageDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Timelapse_\(documentID.uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
    }

    public func recordStrokeSnapshot(renderer: TiledCanvasRenderer) {
        guard isRecordingEnabled, !isPaused else { return }
        guard let cgImg = renderer.renderFlattenedCGImage(maxEdge: 1920),
              let data = cgImg.dataProvider?.data as Data? else { return }

        let idx = frameFiles.count
        let frameURL = storageDirectory.appendingPathComponent(String(format: "frame_%06d.png", idx))
        if let dest = CGImageDestinationCreateWithURL(frameURL as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, cgImg, nil)
            if CGImageDestinationFinalize(dest) {
                frameFiles.append(frameURL)
                capturedFrameCount = frameFiles.count
            }
        }
        _ = data
    }

    public func removeSegment(range: Range<Int>) {
        let clamped = max(0, range.lowerBound)..<min(frameFiles.count, range.upperBound)
        for i in clamped {
            try? FileManager.default.removeItem(at: frameFiles[i])
        }
        frameFiles.removeSubrange(clamped)
        capturedFrameCount = frameFiles.count
    }

    public func exportTimelapseMP4(fps: Double = 30.0, shortFormMaxSeconds: Double? = nil, completion: @escaping (URL?) -> Void) {
        guard !frameFiles.isEmpty else {
            completion(nil)
            return
        }

        let filesSnapshot: [URL]
        if let maxSec = shortFormMaxSeconds {
            let targetFrames = max(1, Int(fps * maxSec))
            if frameFiles.count > targetFrames {
                let strideStep = Double(frameFiles.count) / Double(targetFrames)
                filesSnapshot = (0..<targetFrames).map { frameFiles[min(frameFiles.count - 1, Int(Double($0) * strideStep))] }
            } else {
                filesSnapshot = frameFiles
            }
        } else {
            filesSnapshot = frameFiles
        }

        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("Timelapse_\(UUID().uuidString).mp4")
        DispatchQueue.global(qos: .userInitiated).async {
            guard let firstSrc = CGImageSourceCreateWithURL(filesSnapshot[0] as CFURL, nil),
                  let firstImg = CGImageSourceCreateImageAtIndex(firstSrc, 0, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let width = firstImg.width - (firstImg.width % 2)
            let height = firstImg.height - (firstImg.height % 2)
            guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ])
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ])
            writer.add(input)
            writer.startWriting()
            writer.startSession(atSourceTime: .zero)

            let timescale: Int32 = 600
            let frameDur = CMTime(value: Int64(Double(timescale) / max(1.0, fps)), timescale: timescale)

            for (idx, url) in filesSnapshot.enumerated() {
                while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.01) }
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
                   let pb = AnimationAssistEngine.pixelBuffer(from: img, width: width, height: height) {
                    adaptor.append(pb, withPresentationTime: CMTimeMultiply(frameDur, multiplier: Int32(idx)))
                }
            }

            input.markAsFinished()
            writer.finishWriting {
                DispatchQueue.main.async {
                    completion(writer.status == .completed ? outputURL : nil)
                }
            }
        }
    }
}
