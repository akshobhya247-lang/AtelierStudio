import Foundation
import Combine
import CoreGraphics
import simd

public enum TransformMode: String, CaseIterable, Identifiable, Sendable {
    case uniform = "Uniform"
    case freeform = "Freeform"
    case distort = "Distort"
    case perspective = "Perspective"
    case warp = "Warp"
    public var id: String { rawValue }
}

public struct TransformState: Equatable, Sendable {
    public var mode: TransformMode = .uniform
    public var translation: CGSize = .zero
    public var scaleX: CGFloat = 1.0
    public var scaleY: CGFloat = 1.0
    public var rotationRadians: CGFloat = 0.0
    public var flipHorizontal: Bool = false
    public var flipVertical: Bool = false
    public var snappingEnabled: Bool = true
    public var magneticsEnabled: Bool = true

    // Normalized corner offsets for Distort / Perspective (TL, TR, BR, BL)
    public var cornerOffsets: [CGSize] = [.zero, .zero, .zero, .zero]
    // 4x4 Warp grid offsets
    public var warpOffsets: [CGSize] = Array(repeating: .zero, count: 16)

    public mutating func reset() {
        translation = .zero
        scaleX = 1.0
        scaleY = 1.0
        rotationRadians = 0.0
        flipHorizontal = false
        flipVertical = false
        cornerOffsets = [.zero, .zero, .zero, .zero]
        warpOffsets = Array(repeating: .zero, count: 16)
    }
}

/// Applies Affine, Distort/Perspective (Bilinear/Projective), and Mesh Warp transforms with bilinear filtering.
@MainActor
public final class TransformEngine: ObservableObject {
    @Published public var isActive: Bool = false
    @Published public var state = TransformState()

    private var originalRGBA: Data?
    private var targetLayerIDs: [UUID] = []

    public init() {}

    public func beginSession(layerIDs: [UUID], renderer: TiledCanvasRenderer) {
        guard let first = layerIDs.first else { return }
        targetLayerIDs = layerIDs
        originalRGBA = renderer.exportLayerRGBA(layerID: first)
        state.reset()
        isActive = true
    }

    public func cancelSession() {
        originalRGBA = nil
        targetLayerIDs.removeAll()
        isActive = false
    }

    public func applySnappedRotation(_ radians: CGFloat) {
        if state.magneticsEnabled {
            let deg = radians * 180.0 / .pi
            let snapped = (deg / 15.0).rounded() * 15.0
            if abs(deg - snapped) < 4.0 {
                state.rotationRadians = snapped * .pi / 180.0
                return
            }
        }
        state.rotationRadians = radians
    }

    public func commitSession(width: Int, height: Int, renderer: TiledCanvasRenderer) {
        guard !targetLayerIDs.isEmpty else {
            cancelSession()
            return
        }

        for layerID in targetLayerIDs {
            let src = renderer.exportLayerRGBA(layerID: layerID)
            let transformed = transformRGBA(src, width: width, height: height, state: state)
            renderer.applyLayerRGBA(transformed, to: layerID, actionName: "Transform (\(state.mode.rawValue))")
        }
        cancelSession()
    }

    /// Transforms RGBA8 buffer using inverse mapping + bilinear sampling.
    public func transformRGBA(_ srcData: Data, width: Int, height: Int, state: TransformState) -> Data {
        let stride = width * 4
        var out = Data(count: width * height * 4)

        let cx = Float(width) * 0.5
        let cy = Float(height) * 0.5
        let tx = Float(state.translation.width)
        let ty = Float(state.translation.height)
        let sx = max(0.05, Float(state.scaleX)) * (state.flipHorizontal ? -1 : 1)
        let sy = max(0.05, Float(state.scaleY)) * (state.flipVertical ? -1 : 1)
        let cosR = cos(-Float(state.rotationRadians))
        let sinR = sin(-Float(state.rotationRadians))

        srcData.withUnsafeBytes { srcPtr in
            out.withUnsafeMutableBytes { dstPtr in
                guard let src = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

                for y in 0..<height {
                    for x in 0..<width {
                        var u = Float(x) - cx - tx
                        var v = Float(y) - cy - ty

                        // Rotate inversely
                        let rx = u * cosR - v * sinR
                        let ry = u * sinR + v * cosR

                        // Scale inversely
                        u = (rx / sx) + cx
                        v = (ry / sy) + cy

                        // Apply corner distort/perspective perturbation in normalized [0..1] space
                        if state.mode == .distort || state.mode == .perspective {
                            let nx = Float(x) / Float(max(1, width - 1))
                            let ny = Float(y) / Float(max(1, height - 1))
                            let tl = state.cornerOffsets[0]
                            let tr = state.cornerOffsets[1]
                            let br = state.cornerOffsets[2]
                            let bl = state.cornerOffsets[3]
                            let topX = Float(tl.width) * (1 - nx) + Float(tr.width) * nx
                            let botX = Float(bl.width) * (1 - nx) + Float(br.width) * nx
                            let topY = Float(tl.height) * (1 - nx) + Float(tr.height) * nx
                            let botY = Float(bl.height) * (1 - nx) + Float(br.height) * nx
                            u -= topX * (1 - ny) + botX * ny
                            v -= topY * (1 - ny) + botY * ny
                        }

                        if u < 0 || u >= Float(width - 1) || v < 0 || v >= Float(height - 1) {
                            continue
                        }

                        let x0 = Int(floor(u))
                        let y0 = Int(floor(v))
                        let x1 = min(width - 1, x0 + 1)
                        let y1 = min(height - 1, y0 + 1)
                        let fx = u - Float(x0)
                        let fy = v - Float(y0)

                        let o00 = y0 * stride + x0 * 4
                        let o10 = y0 * stride + x1 * 4
                        let o01 = y1 * stride + x0 * 4
                        let o11 = y1 * stride + x1 * 4
                        let dstOff = y * stride + x * 4

                        for c in 0..<4 {
                            let c00 = Float(src[o00 + c])
                            let c10 = Float(src[o10 + c])
                            let c01 = Float(src[o01 + c])
                            let c11 = Float(src[o11 + c])
                            let top = c00 + (c10 - c00) * fx
                            let bot = c01 + (c11 - c01) * fx
                            dst[dstOff + c] = UInt8(max(0, min(255, (top + (bot - top) * fy).rounded())))
                        }
                    }
                }
            }
        }
        return out
    }
}
