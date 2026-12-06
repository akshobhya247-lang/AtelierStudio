import Foundation
import Combine
import CoreGraphics
import simd

@MainActor
public final class CanvasViewportController: ObservableObject {
    @Published public var panOffset: CGPoint = .zero
    @Published public var zoomScale: CGFloat = 1.0
    @Published public var rotationRadians: CGFloat = 0.0
    @Published public var isFlippedHorizontally: Bool = false

    public let minZoom: CGFloat = 0.05
    public let maxZoom: CGFloat = 64.0

    public init() {}

    public var zoomPercentage: Int {
        Int((zoomScale * 100.0).rounded())
    }

    public func fitToScreen(canvasSize: CGSize, viewSize: CGSize, padding: CGFloat = 48.0) {
        guard canvasSize.width > 0, canvasSize.height > 0,
              viewSize.width > padding * 2, viewSize.height > padding * 2 else { return }
        let scaleX = (viewSize.width - padding * 2) / canvasSize.width
        let scaleY = (viewSize.height - padding * 2) / canvasSize.height
        zoomScale = max(minZoom, min(maxZoom, min(scaleX, scaleY)))
        panOffset = .zero
        rotationRadians = 0.0
    }

    public func fitWidth(canvasSize: CGSize, viewSize: CGSize, padding: CGFloat = 32.0) {
        guard canvasSize.width > 0, viewSize.width > padding * 2 else { return }
        zoomScale = max(minZoom, min(maxZoom, (viewSize.width - padding * 2) / canvasSize.width))
        panOffset = .zero
    }

    public func zoomToActualPixels() {
        zoomScale = 1.0
        panOffset = .zero
    }

    public func zoomTo(percentage: Double) {
        zoomScale = max(minZoom, min(maxZoom, CGFloat(percentage / 100.0)))
    }

    public func resetRotation() {
        rotationRadians = 0.0
    }

    public func toggleHorizontalFlip() {
        isFlippedHorizontally.toggle()
    }

    /// Converts a UIKit view point (in points) into exact canvas pixel coordinates.
    public func viewPointToCanvasPixel(
        _ point: CGPoint,
        canvasSize: CGSize,
        viewSize: CGSize
    ) -> SIMD2<Float> {
        let viewCenter = CGPoint(x: viewSize.width * 0.5, y: viewSize.height * 0.5)
        let dx = point.x - viewCenter.x - panOffset.x
        let dy = point.y - viewCenter.y - panOffset.y

        let c = cos(-rotationRadians)
        let s = sin(-rotationRadians)
        let rx = dx * c - dy * s
        let ry = dx * s + dy * c

        var cx = rx / max(zoomScale, 0.0001)
        let cy = ry / max(zoomScale, 0.0001)
        if isFlippedHorizontally {
            cx = -cx
        }

        return SIMD2<Float>(
            Float(cx + canvasSize.width * 0.5),
            Float(cy + canvasSize.height * 0.5)
        )
    }

    /// Builds column-major 4x4 MVP matrix transforming canvas pixel coordinates [0..W, 0..H] to Metal NDC [-1..1].
    public func buildMetalMVPMatrix(canvasSize: CGSize, viewSize: CGSize) -> simd_float4x4 {
        let vw = Float(max(viewSize.width, 1))
        let vh = Float(max(viewSize.height, 1))
        let cw = Float(canvasSize.width)
        let ch = Float(canvasSize.height)

        // 1. Translate canvas center to origin
        let toOrigin = float4x4(translation: SIMD3<Float>(-cw * 0.5, -ch * 0.5, 0))
        // 2. Flip horizontally if enabled
        let flipX: Float = isFlippedHorizontally ? -1.0 : 1.0
        let scaleMat = float4x4(scale: SIMD3<Float>(Float(zoomScale) * flipX, Float(zoomScale), 1.0))
        // 3. Rotate around Z
        let rotMat = float4x4(rotationZ: Float(rotationRadians))
        // 4. Translate to view center + panOffset
        let toView = float4x4(translation: SIMD3<Float>(vw * 0.5 + Float(panOffset.x), vh * 0.5 + Float(panOffset.y), 0))
        // 5. Ortho projection from view points [0..vw, 0..vh] (top-left origin) to Metal NDC
        let ortho = float4x4.orthoTopLeft(width: vw, height: vh)

        return ortho * toView * rotMat * scaleMat * toOrigin
    }
}

private extension float4x4 {
    init(translation t: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1.0)
    }

    init(scale s: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.0.x = s.x
        columns.1.y = s.y
        columns.2.z = s.z
    }

    init(rotationZ angle: Float) {
        self = matrix_identity_float4x4
        let c = cos(angle)
        let s = sin(angle)
        columns.0 = SIMD4<Float>(c, s, 0, 0)
        columns.1 = SIMD4<Float>(-s, c, 0, 0)
    }

    static func orthoTopLeft(width: Float, height: Float) -> float4x4 {
        var m = matrix_identity_float4x4
        m.columns.0.x = 2.0 / width
        m.columns.1.y = -2.0 / height
        m.columns.3 = SIMD4<Float>(-1.0, 1.0, 0.0, 1.0)
        return m
    }
}
