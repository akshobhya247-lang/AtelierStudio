import XCTest
import simd
@testable import AtelierStudio

final class CreativeEnginesTests: XCTestCase {
    func testColorDropFloodFillRespectsBoundary() {
        // 4x4 canvas with a vertical barrier at x = 2
        let w = 4, h = 4
        var rgba = Data(count: w * h * 4)
        rgba.withUnsafeMutableBytes { ptr in
            let p = ptr.baseAddress!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<h {
                let off = (y * w + 2) * 4
                p[off] = 0; p[off + 1] = 0; p[off + 2] = 0; p[off + 3] = 255
            }
        }

        let filled = ColorDropEngine.floodFill(
            targetRGBA: rgba,
            samplingRGBA: rgba,
            width: w,
            height: h,
            seedX: 0,
            seedY: 0,
            fillColor: StudioColor(red: 1, green: 0, blue: 0, alpha: 1),
            threshold: 0.1
        )

        let leftPixel = ColorDropEngine.samplePixelColor(from: filled, x: 1, y: 2, width: w, height: h)
        let rightPixel = ColorDropEngine.samplePixelColor(from: filled, x: 3, y: 2, width: w, height: h)
        XCTAssertEqual(leftPixel?.red ?? 0, 1.0, accuracy: 0.02)
        XCTAssertEqual(rightPixel?.alpha ?? 1, 0.0, accuracy: 0.02)
    }

    func testSelectionMaskBooleanAndInvert() {
        var maskA = SelectionMask(width: 4, height: 4)
        maskA.alphaBytes[0] = 255
        maskA.alphaBytes[1] = 255

        var maskB = SelectionMask(width: 4, height: 4)
        maskB.alphaBytes[1] = 255
        maskB.alphaBytes[2] = 255

        var intersected = maskA
        intersected.combine(with: maskB, operation: .intersect)
        XCTAssertEqual(intersected.alphaBytes[0], 0)
        XCTAssertEqual(intersected.alphaBytes[1], 255)
        XCTAssertEqual(intersected.alphaBytes[2], 0)

        intersected.invert()
        XCTAssertEqual(intersected.alphaBytes[1], 0)
        XCTAssertEqual(intersected.alphaBytes[0], 255)
    }

    func testQuickShapeRecognizesLineAndCircle() {
        let linePts = (0...20).map { i in SIMD2<Float>(Float(i) * 10, Float(i) * 5) }
        if case let .line(start, end) = QuickShapeRecognizer.recognize(from: linePts) {
            XCTAssertEqual(start.x, 0, accuracy: 0.1)
            XCTAssertEqual(end.x, 200, accuracy: 0.1)
        } else {
            XCTFail("Expected line recognition")
        }

        let circlePts = (0...40).map { i -> SIMD2<Float> in
            let a = Float(i) / 40.0 * 2.0 * .pi
            return SIMD2<Float>(200 + cos(a) * 80, 200 + sin(a) * 80)
        }
        if case let .circle(center, radius) = QuickShapeRecognizer.recognize(from: circlePts) {
            XCTAssertEqual(center.x, 200, accuracy: 2.0)
            XCTAssertEqual(radius, 80, accuracy: 2.0)
        } else {
            XCTFail("Expected circle recognition")
        }
    }

    func testLayeredPSDHeaderAndPaletteACORoundTrip() {
        let layer1 = LayerItem(name: "Ink")
        let rgba = Data(count: 16 * 16 * 4)
        let psd = ImportExportService.buildLayeredPSD(width: 16, height: 16, layers: [(layer1, rgba)], flattenedPreview: nil)
        XCTAssertEqual(String(bytes: psd[0..<4], encoding: .ascii), "8BPS")
        XCTAssertGreaterThan(psd.count, 100)

        let palette = ColourPalette(name: "Test", swatches: [StudioColor(red: 0.2, green: 0.4, blue: 0.8)])
        let aco = PaletteCodecService.exportACO(palette: palette)
        let decoded = PaletteCodecService.importACO(from: aco, name: "Decoded")
        XCTAssertEqual(decoded?.swatches.count, 1)
        XCTAssertEqual(decoded?.swatches.first?.blue ?? 0, 0.8, accuracy: 0.01)
    }

    func testUnicodeTextRasterizationSupportsHindi() {
        let payload = TextLayerPayload(text: "कला स्टूडियो", fontSize: 32, color: .black)
        let data = TextLayerEngine.renderTextToRGBA(
            payload: payload,
            canvasWidth: 400,
            canvasHeight: 200,
            colorProfile: .sRGB
        )
        XCTAssertEqual(data.count, 400 * 200 * 4)
        XCTAssertTrue(data.contains(where: { $0 != 0 }))
    }
}
