import Foundation
import Metal
import MetalKit

/// Central Metal GPU device, command queue, and compiled shader pipelines.
public final class MetalContext {
    public let device: MTLDevice
    public let commandQueue: MTLCommandQueue
    public let shaderLibrary: MTLLibrary

    public let brushStampPipeline: MTLComputePipelineState
    public let smudgeStampPipeline: MTLComputePipelineState
    public let liquifyPipeline: MTLComputePipelineState
    public let blendLayerPipeline: MTLComputePipelineState
    public let viewportRenderPipeline: MTLRenderPipelineState
    public let linearSampler: MTLSamplerState

    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw StudioError.metalDeviceUnavailable
        }
        guard let queue = device.makeCommandQueue() else {
            throw StudioError.metalPipelineBuildFailed("CommandQueue")
        }
        guard let library = device.makeDefaultLibrary() else {
            throw StudioError.metalPipelineBuildFailed("DefaultMTLLibrary")
        }

        self.device = device
        self.commandQueue = queue
        self.shaderLibrary = library

        guard let brushFn = library.makeFunction(name: "brushStampCompute") else {
            throw StudioError.metalPipelineBuildFailed("brushStampCompute")
        }
        self.brushStampPipeline = try device.makeComputePipelineState(function: brushFn)

        guard let smudgeFn = library.makeFunction(name: "smudgeStampCompute") else {
            throw StudioError.metalPipelineBuildFailed("smudgeStampCompute")
        }
        self.smudgeStampPipeline = try device.makeComputePipelineState(function: smudgeFn)

        guard let liquifyFn = library.makeFunction(name: "liquifyCompute") else {
            throw StudioError.metalPipelineBuildFailed("liquifyCompute")
        }
        self.liquifyPipeline = try device.makeComputePipelineState(function: liquifyFn)

        guard let blendFn = library.makeFunction(name: "blendLayerTileCompute") else {
            throw StudioError.metalPipelineBuildFailed("blendLayerTileCompute")
        }
        self.blendLayerPipeline = try device.makeComputePipelineState(function: blendFn)

        guard let vtxFn = library.makeFunction(name: "canvasQuadVertex"),
              let fragFn = library.makeFunction(name: "canvasQuadFragment") else {
            throw StudioError.metalPipelineBuildFailed("canvasQuadShaders")
        }

        let vertexDesc = MTLVertexDescriptor()
        vertexDesc.attributes[0].format = .float2
        vertexDesc.attributes[0].offset = 0
        vertexDesc.attributes[0].bufferIndex = 0
        vertexDesc.attributes[1].format = .float2
        vertexDesc.attributes[1].offset = MemoryLayout<SIMD2<Float>>.stride
        vertexDesc.attributes[1].bufferIndex = 0
        vertexDesc.layouts[0].stride = MemoryLayout<SIMD2<Float>>.stride * 2

        let renderDesc = MTLRenderPipelineDescriptor()
        renderDesc.vertexFunction = vtxFn
        renderDesc.fragmentFunction = fragFn
        renderDesc.vertexDescriptor = vertexDesc
        renderDesc.colorAttachments[0].pixelFormat = .bgra8Unorm

        self.viewportRenderPipeline = try device.makeRenderPipelineState(descriptor: renderDesc)

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .nearest
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else {
            throw StudioError.metalPipelineBuildFailed("SamplerState")
        }
        self.linearSampler = sampler
    }

    public func makeTileTexture(bitDepth: CanvasBitDepth, size: Int = TileMetrics.tileSize) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: bitDepth == .sixteenBit ? .rgba16Float : .rgba8Unorm,
            width: size,
            height: size,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    public func makeTexture2D(width: Int, height: Int, pixelFormat: MTLPixelFormat = .rgba8Unorm) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: max(1, width),
            height: max(1, height),
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }
}
