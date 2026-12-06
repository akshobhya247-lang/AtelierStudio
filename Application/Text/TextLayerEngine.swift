import Foundation
import CoreGraphics
import CoreText
import UIKit

public enum TextLayerEngine {
    /// Registers a user-imported TTF/OTF font for use in text layers.
    public static func registerCustomFont(at url: URL) -> String? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let provider = CGDataProvider(url: url as CFURL),
              let cgFont = CGFont(provider) else {
            return nil
        }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cgFont, &error)
        return cgFont.postScriptName as String?
    }

    public static func availableFontFamilies() -> [String] {
        UIFont.familyNames.sorted()
    }

    /// Rasterizes a Unicode-capable TextLayerPayload (including Hindi/Devanagari & complex scripts) into RGBA8 pixels.
    public static func renderTextToRGBA(
        payload: TextLayerPayload,
        canvasWidth: Int,
        canvasHeight: Int,
        origin: CGPoint = CGPoint(x: 120, y: 120),
        colorProfile: ColorProfile
    ) -> Data {
        var data = Data(count: canvasWidth * canvasHeight * 4)
        let colorSpace = colorProfile.cgColorSpace

        data.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: canvasWidth,
                height: canvasHeight,
                bitsPerComponent: 8,
                bytesPerRow: canvasWidth * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }

            let baseFont = UIFont(name: payload.fontName, size: CGFloat(payload.fontSize))
                ?? UIFont.systemFont(ofSize: CGFloat(payload.fontSize))

            var font = baseFont
            if payload.isItalic,
               let italicDesc = baseFont.fontDescriptor.withSymbolicTraits(.traitItalic) {
                font = UIFont(descriptor: italicDesc, size: CGFloat(payload.fontSize))
            }

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = CGFloat(payload.lineSpacing)
            switch payload.alignment {
            case .leading: paragraph.alignment = .left
            case .center: paragraph.alignment = .center
            case .trailing: paragraph.alignment = .right
            }

            let uiColor = UIColor(
                red: CGFloat(payload.color.red),
                green: CGFloat(payload.color.green),
                blue: CGFloat(payload.color.blue),
                alpha: CGFloat(payload.color.alpha)
            )

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: uiColor,
                .kern: CGFloat(payload.letterSpacing),
                .paragraphStyle: paragraph
            ]
            if payload.isUnderlined {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }

            let attrString = NSAttributedString(string: payload.text, attributes: attrs)
            let framesetter = CTFramesetterCreateWithAttributedString(attrString)
            let textRect = CGRect(
                x: origin.x,
                y: max(0, CGFloat(canvasHeight) - origin.y - CGFloat(canvasHeight) * 0.7),
                width: max(100, CGFloat(canvasWidth) - origin.x * 2),
                height: CGFloat(canvasHeight) * 0.7
            )
            let path = CGPath(rect: textRect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attrString.length), path, nil)
            CTFrameDraw(frame, ctx)
        }

        return data
    }

    @MainActor
    public static func rasterizeTextLayer(
        layerID: UUID,
        document: ArtworkDocument,
        renderer: TiledCanvasRenderer
    ) {
        guard let idx = document.layerStack.index(of: layerID),
              let payload = document.layerStack.layers[idx].textPayload else { return }

        let rgba = renderTextToRGBA(
            payload: payload,
            canvasWidth: document.canvasSpec.widthPx,
            canvasHeight: document.canvasSpec.heightPx,
            colorProfile: document.canvasSpec.colorProfile
        )

        document.mutateLayerWithUndo(actionName: "Rasterise Text") { stack in
            if let i = stack.index(of: layerID) {
                var updated = stack.layers[i]
                updated.kind = .raster
                updated.textPayload = nil
                var list = stack.layers
                list[i] = updated
                stack.replaceAll(with: list, activeID: updated.id)
            }
        }
        renderer.applyLayerRGBA(rgba, to: layerID, actionName: "Rasterise Text")
    }
}
