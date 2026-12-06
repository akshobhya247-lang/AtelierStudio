import XCTest
import simd
@testable import AtelierStudio

final class StrokeAndViewportTests: XCTestCase {
    func testStrokeInterpolatorGeneratesContinuousDabsWithPressure() {
        let interpolator = StrokeInterpolator()
        let brush = BrushLibraryModel.defaultBrushes[2] // Studio Technical Pen
        let start = StrokeInputSample(position: SIMD2<Float>(100, 100), pressure: 0.2)
        let end = StrokeInputSample(position: SIMD2<Float>(300, 100), pressure: 0.95)

        let initialDabs = interpolator.beginStroke(at: start, brush: brush, color: .black, sizePx: 20, opacity: 1.0)
        let movedDabs = interpolator.appendSample(end, brush: brush, color: .black, sizePx: 20, opacity: 1.0)
        interpolator.endStroke()

        XCTAssertEqual(initialDabs.count, 1)
        XCTAssertGreaterThan(movedDabs.count, 10)
        XCTAssertGreaterThan(movedDabs.last!.radiusPx, initialDabs.first!.radiusPx)
    }

    @MainActor
    func testViewportPointConversionRoundTripsWithRotationAndFlip() {
        let viewport = CanvasViewportController()
        viewport.zoomScale = 0.75
        viewport.panOffset = CGPoint(x: 42, y: -28)
        viewport.rotationRadians = 0.6
        viewport.isFlippedHorizontally = true

        let canvasSize = CGSize(width: 2000, height: 1500)
        let viewSize = CGSize(width: 1194, height: 834)
        let viewPoint = CGPoint(x: 512, y: 390)

        let canvasPixel = viewport.viewPointToCanvasPixel(viewPoint, canvasSize: canvasSize, viewSize: viewSize)
        XCTAssertFalse(canvasPixel.x.isNaN)
        XCTAssertFalse(canvasPixel.y.isNaN)

        let mvp = viewport.buildMetalMVPMatrix(canvasSize: canvasSize, viewSize: viewSize)
        let clip = mvp * SIMD4<Float>(canvasPixel.x, canvasPixel.y, 0, 1)
        let reconstructedX = ((clip.x + 1.0) * 0.5) * Float(viewSize.width)
        let reconstructedY = ((1.0 - clip.y) * 0.5) * Float(viewSize.height)

        XCTAssertEqual(Double(reconstructedX), Double(viewPoint.x), accuracy: 0.05)
        XCTAssertEqual(Double(reconstructedY), Double(viewPoint.y), accuracy: 0.05)
    }

    func testDeviceCapabilityBudgetBounds() {
        let budget = DeviceCapabilityBudget(physicalMemoryBytes: 8 * 1024 * 1024 * 1024, maxTextureDimension: 16384)
        let layers4K = budget.maximumLayers(width: 4096, height: 4096, bitDepth: .eightBit)
        let layers2K = budget.maximumLayers(width: 2048, height: 2048, bitDepth: .eightBit)
        XCTAssertGreaterThan(layers2K, layers4K)
        XCTAssertGreaterThanOrEqual(layers4K, 4)
        XCTAssertTrue(budget.isSupportedCanvasSize(width: 4096, height: 4096))
        XCTAssertFalse(budget.isSupportedCanvasSize(width: 20000, height: 20000))
    }
}
