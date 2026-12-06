import Foundation
import UIKit

/// Executes pixel-level layer operations (Merge Down, Merge Selected, Flatten, Clear, Export Layer PNG) with full Undo/Redo.
@MainActor
public enum LayerOperationsService {
    public static func mergeDown(layerID: UUID, document: ArtworkDocument, renderer: TiledCanvasRenderer) {
        guard let upperIdx = document.layerStack.index(of: layerID), upperIdx > 0 else { return }
        let upper = document.layerStack.layers[upperIdx]
        let lower = document.layerStack.layers[upperIdx - 1]
        guard upper.kind == .raster, lower.kind == .raster, !lower.isLocked else { return }

        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let upperRGBA = renderer.exportLayerRGBA(layerID: upper.id)
        let lowerRGBA = renderer.exportLayerRGBA(layerID: lower.id)

        var merged = lowerRGBA
        upperRGBA.withUnsafeBytes { uPtr in
            merged.withUnsafeMutableBytes { lPtr in
                guard let u = uPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let l = lPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

                for i in 0..<(width * height) {
                    let off = i * 4
                    let sa = (Float(u[off + 3]) / 255.0) * upper.opacity
                    if sa <= 0.0005 { continue }
                    let da = Float(l[off + 3]) / 255.0
                    let outA = sa + da * (1.0 - sa)
                    for c in 0..<3 {
                        let sc = Float(u[off + c]) * upper.opacity
                        let dc = Float(l[off + c])
                        l[off + c] = UInt8(max(0, min(255, (sc + dc * (1.0 - sa)).rounded())))
                    }
                    l[off + 3] = UInt8(max(0, min(255, (outA * 255.0).rounded())))
                }
            }
        }

        renderer.applyLayerRGBA(merged, to: lower.id, actionName: "Merge Down")
        document.deleteLayerWithUndo(id: upper.id)
    }

    public static func flattenArtwork(document: ArtworkDocument, renderer: TiledCanvasRenderer) {
        guard document.layerStack.layers.count > 1,
              let cgImage = renderer.renderFlattenedCGImage(includeBackground: !document.canvasSpec.isTransparentBackground) else {
            return
        }

        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        var rgba = Data(count: width * height * 4)
        rgba.withUnsafeMutableBytes { ptr in
            if let ctx = CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: document.canvasSpec.colorProfile.cgColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }

        let flattenedLayer = LayerItem(name: "Flattened Artwork")
        document.mutateLayerWithUndo(actionName: "Flatten Artwork") { stack in
            stack.replaceAll(with: [flattenedLayer], activeID: flattenedLayer.id)
        }
        renderer.applyLayerRGBA(rgba, to: flattenedLayer.id, actionName: "Flatten Artwork")
    }

    public static func clearLayer(layerID: UUID, document: ArtworkDocument, renderer: TiledCanvasRenderer, selectionMask: SelectionMask?) {
        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let zeros = Data(count: width * height * document.canvasSpec.bitDepth.bytesPerPixel)
        renderer.applyLayerRGBA(zeros, to: layerID, actionName: "Clear Layer", selectionMask: selectionMask)
    }

    public static func exportLayerPNG(layerID: UUID, document: ArtworkDocument, renderer: TiledCanvasRenderer) -> URL? {
        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let rgba = renderer.exportLayerRGBA(layerID: layerID)
        guard let provider = CGDataProvider(data: rgba as CFData),
              let img = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: document.canvasSpec.colorProfile.cgColorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ),
              let png = UIImage(cgImage: img).pngData() else {
            return nil
        }

        let layerName = document.layerStack.layers.first(where: { $0.id == layerID })?.name ?? "Layer"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(layerName).png")
        try? png.write(to: url, options: [.atomic])
        return url
    }
}
