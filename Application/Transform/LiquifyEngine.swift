import Foundation
import Combine
import Metal
import simd

public enum LiquifyMode: UInt32, CaseIterable, Identifiable, Sendable {
    case push = 0
    case twirlCW = 1
    case twirlCCW = 2
    case pinch = 3
    case expand = 4
    case crystals = 5
    case edge = 6
    case reconstruct = 7

    public var id: UInt32 { rawValue }

    public var label: String {
        switch self {
        case .push: return "Push"
        case .twirlCW: return "Twirl CW"
        case .twirlCCW: return "Twirl CCW"
        case .pinch: return "Pinch"
        case .expand: return "Expand"
        case .crystals: return "Crystals"
        case .edge: return "Edge"
        case .reconstruct: return "Reconstruct"
        }
    }
}

struct MetalLiquifyParams {
    var center: SIMD2<Float>
    var delta: SIMD2<Float>
    var radius: Float
    var strength: Float
    var mode: UInt32
    var seed: Float
}

/// GPU-accelerated Liquify engine operating on full-layer Metal textures with non-destructive Reconstruct support.
@MainActor
public final class LiquifyEngine: ObservableObject {
    @Published public var isActive: Bool = false
    @Published public var mode: LiquifyMode = .push
    @Published public var brushRadiusPx: Float = 120.0
    @Published public var strength: Float = 0.55

    private var workingTex: MTLTexture?
    private var scratchTex: MTLTexture?
    private var originalTex: MTLTexture?
    private var targetLayerID: UUID?
    private var width: Int = 0
    private var height: Int = 0

    public init() {}

    public func beginSession(layerID: UUID, renderer: TiledCanvasRenderer) {
        let w = renderer.document.canvasSpec.widthPx
        let h = renderer.document.canvasSpec.heightPx
        let ctx = renderer.metalContext

        guard let work = ctx.makeTexture2D(width: w, height: h),
              let scratch = ctx.makeTexture2D(width: w, height: h),
              let orig = ctx.makeTexture2D(width: w, height: h) else { return }

        let rgba = renderer.exportLayerRGBA(layerID: layerID)
        let bytesPerRow = w * 4
        rgba.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            let region = MTLRegionMake2D(0, 0, w, h)
            work.replace(region: region, mipmapLevel: 0, withBytes: base, bytesPerRow: bytesPerRow)
            orig.replace(region: region, mipmapLevel: 0, withBytes: base, bytesPerRow: bytesPerRow)
        }

        self.workingTex = work
        self.scratchTex = scratch
        self.originalTex = orig
        self.targetLayerID = layerID
        self.width = w
        self.height = h
        self.isActive = true
    }

    public func applyBrushAt(center: SIMD2<Float>, delta: SIMD2<Float>, metalContext: MetalContext) {
        guard let work = workingTex, let scratch = scratchTex, let orig = originalTex,
              let cmd = metalContext.commandQueue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else { return }

        var params = MetalLiquifyParams(
            center: center,
            delta: delta,
            radius: brushRadiusPx,
            strength: strength,
            mode: mode.rawValue,
            seed: Float.random(in: 0...100)
        )

        enc.setComputePipelineState(metalContext.liquifyPipeline)
        enc.setTexture(work, index: 0)
        enc.setTexture(orig, index: 1)
        enc.setTexture(scratch, index: 2)
        enc.setBytes(&params, length: MemoryLayout<MetalLiquifyParams>.stride, index: 0)

        let w = metalContext.liquifyPipeline.threadExecutionWidth
        let h = max(1, metalContext.liquifyPipeline.maxTotalThreadsPerThreadgroup / w)
        enc.dispatchThreads(
            MTLSize(width: width, height: height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1)
        )
        enc.endEncoding()

        if let blit = cmd.makeBlitCommandEncoder() {
            blit.copy(
                from: scratch, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: width, height: height, depth: 1),
                to: work, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            blit.endEncoding()
        }

        cmd.commit()
        cmd.waitUntilCompleted()
    }

    public func commitSession(renderer: TiledCanvasRenderer) {
        guard let work = workingTex, let layerID = targetLayerID else {
            cancelSession()
            return
        }
        let bytesPerRow = width * 4
        var out = Data(count: bytesPerRow * height)
        out.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                work.getBytes(base, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
        }
        renderer.applyLayerRGBA(out, to: layerID, actionName: "Liquify (\(mode.label))")
        cancelSession()
    }

    public func cancelSession() {
        workingTex = nil
        scratchTex = nil
        originalTex = nil
        targetLayerID = nil
        isActive = false
    }
}
