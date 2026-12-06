import Foundation
import Combine
import CoreGraphics
import UIKit

public struct StoryboardPage: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var layerID: UUID

    public init(id: UUID = UUID(), title: String, layerID: UUID) {
        self.id = id
        self.title = title
        self.layerID = layerID
    }
}

/// Manages Page Assist multi-page storyboard workflows, PDF page import, and multi-page PDF export.
@MainActor
public final class PageAssistEngine: ObservableObject {
    @Published public var isEnabled: Bool = false
    @Published public var pages: [StoryboardPage] = []
    @Published public var currentPageIndex: Int = 0

    public init() {}

    public func syncFromDocument(_ document: ArtworkDocument) {
        if pages.isEmpty {
            pages = document.layerStack.layers.enumerated().map { idx, layer in
                StoryboardPage(title: "Page \(idx + 1)", layerID: layer.id)
            }
        }
    }

    public func addPage(document: ArtworkDocument) {
        let layer = document.layerStack.addLayer(name: "Page \(pages.count + 1)")
        pages.append(StoryboardPage(title: "Page \(pages.count + 1)", layerID: layer.id))
        selectPage(index: pages.count - 1, document: document)
    }

    public func selectPage(index: Int, document: ArtworkDocument) {
        guard pages.indices.contains(index) else { return }
        currentPageIndex = index
        let targetID = pages[index].layerID
        document.layerStack.activeLayerID = targetID
        for layer in document.layerStack.layers {
            document.layerStack.setVisibility(id: layer.id, isVisible: layer.id == targetID)
        }
    }

    public func exportMultiPagePDF(document: ArtworkDocument, renderer: TiledCanvasRenderer) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(document.title)_Pages.pdf")
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: pageRect)

        let savedVis = document.layerStack.layers.map { ($0.id, $0.isVisible) }
        defer {
            for (id, vis) in savedVis { document.layerStack.setVisibility(id: id, isVisible: vis) }
            renderer.invalidateAllCompositeTiles()
        }

        do {
            try pdfRenderer.writePDF(to: url) { context in
                for layer in document.layerStack.layers {
                    for other in document.layerStack.layers {
                        document.layerStack.setVisibility(id: other.id, isVisible: other.id == layer.id)
                    }
                    renderer.invalidateAllCompositeTiles()
                    if let cgImg = renderer.renderFlattenedCGImage() {
                        context.beginPage()
                        UIImage(cgImage: cgImg).draw(in: pageRect)
                    }
                }
            }
            return url
        } catch {
            return nil
        }
    }

    public func importPDF(from url: URL, into document: ArtworkDocument, renderer: TiledCanvasRenderer) -> Bool {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let pdfDoc = CGPDFDocument(url as CFURL) else { return false }
        let pageCount = pdfDoc.numberOfPages
        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx

        for p in 1...min(pageCount, 30) {
            guard let page = pdfDoc.page(at: p) else { continue }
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
                    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    let mediaBox = page.getBoxRect(.mediaBox)
                    let scale = min(CGFloat(width) / max(1, mediaBox.width), CGFloat(height) / max(1, mediaBox.height))
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.drawPDFPage(page)
                }
            }
            let newLayer = document.layerStack.addLayer(name: "PDF Page \(p)")
            renderer.applyLayerRGBA(rgba, to: newLayer.id, actionName: "Import PDF Page \(p)")
            pages.append(StoryboardPage(title: "Page \(pages.count + 1)", layerID: newLayer.id))
        }
        return true
    }
}
