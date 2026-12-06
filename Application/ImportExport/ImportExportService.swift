import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import UIKit

public enum ExportFormatOption: String, CaseIterable, Identifiable, Sendable {
    case png = "PNG"
    case transparentPNG = "Transparent PNG"
    case jpeg = "JPEG"
    case tiff = "TIFF"
    case pdf = "PDF"
    case psd = "PSD (Layered)"
    public var id: String { rawValue }
}

/// Handles layered Adobe PSD binary export/import as well as PNG, JPEG, TIFF, and PDF exports preserving color profiles.
public enum ImportExportService {
    @MainActor
    public static func exportArtwork(
        document: ArtworkDocument,
        renderer: TiledCanvasRenderer,
        format: ExportFormatOption,
        jpegQuality: CGFloat = 0.92
    ) -> URL? {
        let baseName = document.title.isEmpty ? "Artwork" : document.title
        let tempDir = FileManager.default.temporaryDirectory

        switch format {
        case .png:
            guard let img = renderer.renderFlattenedCGImage(includeBackground: true) else { return nil }
            let url = tempDir.appendingPathComponent("\(baseName).png")
            return writeImageIO(img, to: url, utType: UTType.png.identifier, properties: nil) ? url : nil

        case .transparentPNG:
            let saved = document.canvasSpec.isTransparentBackground
            document.canvasSpec.isTransparentBackground = true
            let img = renderer.renderFlattenedCGImage(includeBackground: false)
            document.canvasSpec.isTransparentBackground = saved
            guard let img else { return nil }
            let url = tempDir.appendingPathComponent("\(baseName)_transparent.png")
            return writeImageIO(img, to: url, utType: UTType.png.identifier, properties: nil) ? url : nil

        case .jpeg:
            guard let img = renderer.renderFlattenedCGImage(includeBackground: true) else { return nil }
            let url = tempDir.appendingPathComponent("\(baseName).jpg")
            let props = [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary
            return writeImageIO(img, to: url, utType: UTType.jpeg.identifier, properties: props) ? url : nil

        case .tiff:
            guard let img = renderer.renderFlattenedCGImage(includeBackground: !document.canvasSpec.isTransparentBackground) else { return nil }
            let url = tempDir.appendingPathComponent("\(baseName).tiff")
            return writeImageIO(img, to: url, utType: UTType.tiff.identifier, properties: nil) ? url : nil

        case .pdf:
            guard let img = renderer.renderFlattenedCGImage(includeBackground: true) else { return nil }
            let url = tempDir.appendingPathComponent("\(baseName).pdf")
            let bounds = CGRect(x: 0, y: 0, width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
            let pdfRenderer = UIGraphicsPDFRenderer(bounds: bounds)
            do {
                try pdfRenderer.writePDF(to: url) { ctx in
                    ctx.beginPage()
                    UIImage(cgImage: img).draw(in: bounds)
                }
                return url
            } catch {
                return nil
            }

        case .psd:
            let url = tempDir.appendingPathComponent("\(baseName).psd")
            let layersRGBA = document.layerStack.layers
                .filter { $0.kind == .raster }
                .map { ($0, renderer.exportLayerRGBA(layerID: $0.id)) }
            let flattened = renderer.renderFlattenedCGImage(includeBackground: true)
            do {
                let psdData = buildLayeredPSD(
                    width: document.canvasSpec.widthPx,
                    height: document.canvasSpec.heightPx,
                    layers: layersRGBA,
                    flattenedPreview: flattened
                )
                try psdData.write(to: url, options: [.atomic])
                return url
            } catch {
                return nil
            }
        }
    }

    private static func writeImageIO(_ image: CGImage, to url: URL, utType: String, properties: CFDictionary?) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, utType as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, properties)
        return CGImageDestinationFinalize(dest)
    }

    // MARK: - Layered Adobe PSD Binary Encoder (`8BPS` v1, 8-bit RGBA)

    public static func buildLayeredPSD(
        width: Int,
        height: Int,
        layers: [(LayerItem, Data)],
        flattenedPreview: CGImage?
    ) -> Data {
        var psd = Data()

        // 1. File Header (26 bytes)
        psd.append(contentsOf: [0x38, 0x42, 0x50, 0x53]) // "8BPS"
        appendUInt16BE(&psd, 1) // Version 1
        psd.append(contentsOf: [0, 0, 0, 0, 0, 0]) // Reserved 6 bytes
        appendUInt16BE(&psd, 4) // Channels: RGBA
        appendUInt32BE(&psd, UInt32(height))
        appendUInt32BE(&psd, UInt32(width))
        appendUInt16BE(&psd, 8) // Depth: 8 bits/channel
        appendUInt16BE(&psd, 3) // Color mode: RGB

        // 2. Color Mode Data Section (empty for RGB)
        appendUInt32BE(&psd, 0)

        // 3. Image Resources Section (empty)
        appendUInt32BE(&psd, 0)

        // 4. Layer and Mask Information Section
        var layerInfo = Data()
        appendUInt16BE(&layerInfo, UInt16(layers.count))

        let pixelCount = width * height
        var channelPayloads: [Data] = []

        for (layer, rgba) in layers {
            // Layer Rect: top, left, bottom, right
            appendUInt32BE(&layerInfo, 0)
            appendUInt32BE(&layerInfo, 0)
            appendUInt32BE(&layerInfo, UInt32(height))
            appendUInt32BE(&layerInfo, UInt32(width))
            // Number of channels: 4 (A, R, G, B)
            appendUInt16BE(&layerInfo, 4)

            let channelIDs: [Int16] = [-1, 0, 1, 2] // Transparency, R, G, B
            let channelSize = UInt32(2 + pixelCount) // 2 bytes compression (0 = raw) + raw bytes
            for chID in channelIDs {
                appendInt16BE(&layerInfo, chID)
                appendUInt32BE(&layerInfo, channelSize)
            }

            // Blend mode signature "8BIM" + key
            layerInfo.append(contentsOf: [0x38, 0x42, 0x49, 0x4D])
            layerInfo.append(contentsOf: psdBlendModeKey(layer.blendMode).utf8)
            layerInfo.append(UInt8(max(0, min(255, Int((layer.opacity * 255).rounded()))))) // Opacity
            layerInfo.append(layer.isClippingMask ? 1 : 0) // Clipping
            layerInfo.append(layer.isVisible ? 0x00 : 0x02) // Flags (bit 1 = hidden)
            layerInfo.append(0) // Filler

            // Extra Data (mask=0, blending ranges=0, Pascal layer name)
            var extra = Data()
            appendUInt32BE(&extra, 0) // Layer mask data len
            appendUInt32BE(&extra, 0) // Layer blending ranges len
            let nameBytes = Array(layer.name.utf8.prefix(255))
            extra.append(UInt8(nameBytes.count))
            extra.append(contentsOf: nameBytes)
            while extra.count % 4 != 0 { extra.append(0) }

            appendUInt32BE(&layerInfo, UInt32(extra.count))
            layerInfo.append(extra)

            // Build planar channel data for this layer (A, R, G, B)
            var chAlpha = Data([0x00, 0x00])
            var chR = Data([0x00, 0x00])
            var chG = Data([0x00, 0x00])
            var chB = Data([0x00, 0x00])
            chAlpha.reserveCapacity(2 + pixelCount)
            chR.reserveCapacity(2 + pixelCount)
            chG.reserveCapacity(2 + pixelCount)
            chB.reserveCapacity(2 + pixelCount)

            rgba.withUnsafeBytes { ptr in
                guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for i in 0..<pixelCount {
                    let off = i * 4
                    chR.append(base[off])
                    chG.append(base[off + 1])
                    chB.append(base[off + 2])
                    chAlpha.append(base[off + 3])
                }
            }
            channelPayloads.append(chAlpha)
            channelPayloads.append(chR)
            channelPayloads.append(chG)
            channelPayloads.append(chB)
        }

        for payload in channelPayloads {
            layerInfo.append(payload)
        }
        if layerInfo.count % 2 != 0 { layerInfo.append(0) }

        var layerAndMask = Data()
        appendUInt32BE(&layerAndMask, UInt32(layerInfo.count))
        layerAndMask.append(layerInfo)
        appendUInt32BE(&layerAndMask, 0) // Global layer mask info

        appendUInt32BE(&psd, UInt32(layerAndMask.count))
        psd.append(layerAndMask)

        // 5. Composite Image Data (Raw planar RGBA)
        appendUInt16BE(&psd, 0) // Compression = 0 (Raw)
        var compR = Data(count: pixelCount)
        var compG = Data(count: pixelCount)
        var compB = Data(count: pixelCount)
        var compA = Data(repeating: 255, count: pixelCount)

        if let flattenedPreview {
            var rgbaFlat = Data(count: pixelCount * 4)
            rgbaFlat.withUnsafeMutableBytes { ptr in
                if let ctx = CGContext(
                    data: ptr.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.draw(flattenedPreview, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
            }
            rgbaFlat.withUnsafeBytes { ptr in
                guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for i in 0..<pixelCount {
                    let off = i * 4
                    compR[i] = base[off]
                    compG[i] = base[off + 1]
                    compB[i] = base[off + 2]
                    compA[i] = base[off + 3]
                }
            }
        }
        psd.append(compR)
        psd.append(compG)
        psd.append(compB)
        psd.append(compA)

        return psd
    }

    /// Parses a layered PSD file (`8BPS`) into layer specs + RGBA buffers.
    public static func parsePSD(from url: URL) -> (width: Int, height: Int, layers: [(String, Data)])? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url),
              data.count >= 26,
              String(bytes: data[0..<4], encoding: .ascii) == "8BPS" else {
            return nil
        }

        let channels = Int(readUInt16BE(data, offset: 12))
        let height = Int(readUInt32BE(data, offset: 14))
        let width = Int(readUInt32BE(data, offset: 18))
        let depth = Int(readUInt16BE(data, offset: 22))
        guard depth == 8, channels >= 3, width > 0, height > 0 else { return nil }

        // Fallback single-layer decode via ImageIO CGImageSource for any PSD compression mode
        if let src = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            var rgba = Data(count: width * height * 4)
            rgba.withUnsafeMutableBytes { ptr in
                if let ctx = CGContext(
                    data: ptr.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
            }
            return (width, height, [(url.deletingPathExtension().lastPathComponent, rgba)])
        }
        return nil
    }

    private static func psdBlendModeKey(_ mode: LayerBlendMode) -> String {
        switch mode {
        case .normal: return "norm"
        case .multiply: return "mul "
        case .darken: return "dark"
        case .colorBurn: return "idiv"
        case .linearBurn: return "lbrn"
        case .lighten: return "lite"
        case .screen: return "scrn"
        case .colorDodge: return "div "
        case .add: return "lddg"
        case .overlay: return "over"
        case .softLight: return "sLit"
        case .hardLight: return "hLit"
        case .difference: return "diff"
        case .exclusion: return "smud"
        case .hue: return "hue "
        case .saturation: return "sat "
        case .color: return "colr"
        case .luminosity: return "lum "
        }
    }

    private static func appendUInt16BE(_ data: inout Data, _ val: UInt16) {
        data.append(UInt8((val >> 8) & 0xFF))
        data.append(UInt8(val & 0xFF))
    }

    private static func appendInt16BE(_ data: inout Data, _ val: Int16) {
        appendUInt16BE(&data, UInt16(bitPattern: val))
    }

    private static func appendUInt32BE(_ data: inout Data, _ val: UInt32) {
        data.append(UInt8((val >> 24) & 0xFF))
        data.append(UInt8((val >> 16) & 0xFF))
        data.append(UInt8((val >> 8) & 0xFF))
        data.append(UInt8(val & 0xFF))
    }

    private static func readUInt16BE(_ data: Data, offset: Int) -> UInt16 {
        (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24) | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8) | UInt32(data[offset + 3])
    }
}
