import Foundation
import Metal
import MetalKit
import CoreGraphics
import Combine
import simd

struct MetalBrushStampParams {
    var centerInTile: SIMD2<Float>
    var radiusPx: Float
    var rotationRad: Float
    var color: SIMD4<Float>
    var flow: Float
    var hardness: Float
    var grainScale: Float
    var grainDepth: Float
    var isEraser: UInt32
    var alphaLock: UInt32
    var shapeKind: UInt32
    var smudgeStrength: Float
    var smudgeDelta: SIMD2<Float>
    var wetDilution: Float
    var wetCharge: Float
}

struct MetalLayerCompositeParams {
    var opacity: Float
    var blendMode: UInt32
    var isClipped: UInt32
}

struct MetalViewportUniforms {
    var mvpMatrix: simd_float4x4
    var backgroundColor: SIMD4<Float>
    var isTransparent: UInt32
    var canvasSize: SIMD2<Float>
}

/// GPU-accelerated tiled renderer managing sparse layer textures, brush/smudge/eraser stamping, compositing, and raster read/write.
@MainActor
public final class TiledCanvasRenderer: NSObject, MTKViewDelegate, ObservableObject {
    public let metalContext: MetalContext
    public let document: ArtworkDocument
    public let viewport: CanvasViewportController

    private var layerTileTextures: [UUID: [TileCoordinate: MTLTexture]] = [:]
    private var compositeTileTextures: [TileCoordinate: MTLTexture] = [:]
    private var smudgeScratchTile: MTLTexture?
    private var dirtyCompositeTiles: Set<TileCoordinate> = []
    private var activeStrokeBeforeSnapshots: [TileCoordinate: Data?] = [:]
    private var activeStrokeLayerID: UUID?
    private var activeStrokeActionName: String = "Brush Stroke"

    private var cancellables = Set<AnyCancellable>()

    public init(metalContext: MetalContext, document: ArtworkDocument, viewport: CanvasViewportController) {
        self.metalContext = metalContext
        self.document = document
        self.viewport = viewport
        super.init()

        self.smudgeScratchTile = metalContext.makeTileTexture(bitDepth: document.canvasSpec.bitDepth)
        invalidateAllCompositeTiles()
        observeDocumentChanges()
    }

    private func observeDocumentChanges() {
        document.tileInvalidationSubject
            .receive(on: DispatchQueue.main)
            .sink { [weak self] pairs in
                guard let self else { return }
                for (layerID, coord) in pairs {
                    self.layerTileTextures[layerID]?.removeValue(forKey: coord)
                    self.dirtyCompositeTiles.insert(coord)
                }
            }
            .store(in: &cancellables)

        document.layerStack.$layers
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.invalidateAllCompositeTiles()
            }
            .store(in: &cancellables)
    }

    public func invalidateAllCompositeTiles() {
        let cols = document.canvasSpec.tileColumns
        let rows = document.canvasSpec.tileRows
        for ty in 0..<rows {
            for tx in 0..<cols {
                dirtyCompositeTiles.insert(TileCoordinate(x: tx, y: ty))
            }
        }
    }

    // MARK: - Stroke Lifecycle & GPU Stamping (Brush, Eraser, Smudge)

    public func beginStroke(on layerID: UUID, actionName: String) {
        activeStrokeLayerID = layerID
        activeStrokeActionName = actionName
        activeStrokeBeforeSnapshots.removeAll()
    }

    public func stampDabs(
        _ dabs: [BrushDab],
        on layer: LayerItem,
        mode: ActivePaintingTool,
        smudgeStrength: Float = 0.75
    ) {
        guard !dabs.isEmpty, !layer.isLocked, layer.kind == .raster else { return }
        guard let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else { return }

        let tileSize = Float(TileMetrics.tileSize)
        let maxCol = document.canvasSpec.tileColumns - 1
        let maxRow = document.canvasSpec.tileRows - 1

        let w = metalContext.brushStampPipeline.threadExecutionWidth
        let h = max(1, metalContext.brushStampPipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadsPerGrid = MTLSize(width: TileMetrics.tileSize, height: TileMetrics.tileSize, depth: 1)

        for dab in dabs {
            let minX = max(0, Int(floor((dab.center.x - dab.radiusPx - 2) / tileSize)))
            let maxX = min(maxCol, Int(floor((dab.center.x + dab.radiusPx + 2) / tileSize)))
            let minY = max(0, Int(floor((dab.center.y - dab.radiusPx - 2) / tileSize)))
            let maxY = min(maxRow, Int(floor((dab.center.y + dab.radiusPx + 2) / tileSize)))
            guard minX <= maxX, minY <= maxY else { continue }

            for ty in minY...maxY {
                for tx in minX...maxX {
                    let coord = TileCoordinate(x: tx, y: ty)
                    if activeStrokeBeforeSnapshots[coord] == nil {
                        activeStrokeBeforeSnapshots[coord] = document.tileStore.compressedTile(layerID: layer.id, coord: coord)
                    }

                    guard let tileTex = getOrCreateLayerTileTexture(layerID: layer.id, coord: coord) else { continue }

                    var params = MetalBrushStampParams(
                        centerInTile: SIMD2<Float>(
                            dab.center.x - Float(tx) * tileSize,
                            dab.center.y - Float(ty) * tileSize
                        ),
                        radiusPx: dab.radiusPx,
                        rotationRad: dab.rotationRad,
                        color: dab.color.simd4,
                        flow: dab.flow,
                        hardness: dab.hardness,
                        grainScale: dab.grainScale,
                        grainDepth: dab.grainDepth,
                        isEraser: mode == .eraser ? 1 : 0,
                        alphaLock: layer.isAlphaLocked ? 1 : 0,
                        shapeKind: dab.shapeKind.rawValue,
                        smudgeStrength: mode == .smudge ? smudgeStrength : 0,
                        smudgeDelta: dab.smudgeDelta,
                        wetDilution: dab.wetDilution,
                        wetCharge: dab.wetCharge
                    )

                    if mode == .smudge, let scratch = smudgeScratchTile {
                        if let encoder = commandBuffer.makeComputeCommandEncoder() {
                            encoder.setComputePipelineState(metalContext.smudgeStampPipeline)
                            encoder.setTexture(tileTex, index: 0)
                            encoder.setTexture(scratch, index: 1)
                            encoder.setBytes(&params, length: MemoryLayout<MetalBrushStampParams>.stride, index: 0)
                            encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
                            encoder.endEncoding()
                        }
                        if let blit = commandBuffer.makeBlitCommandEncoder() {
                            blit.copy(
                                from: scratch, sourceSlice: 0, sourceLevel: 0,
                                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                                sourceSize: MTLSize(width: tileTex.width, height: tileTex.height, depth: 1),
                                to: tileTex, destinationSlice: 0, destinationLevel: 0,
                                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                            )
                            blit.endEncoding()
                        }
                    } else if let encoder = commandBuffer.makeComputeCommandEncoder() {
                        encoder.setComputePipelineState(metalContext.brushStampPipeline)
                        encoder.setTexture(tileTex, index: 0)
                        encoder.setBytes(&params, length: MemoryLayout<MetalBrushStampParams>.stride, index: 0)
                        encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
                        encoder.endEncoding()
                    }

                    dirtyCompositeTiles.insert(coord)
                }
            }
        }

        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
    }

    public func commitStroke() {
        guard let layerID = activeStrokeLayerID, !activeStrokeBeforeSnapshots.isEmpty else {
            activeStrokeLayerID = nil
            return
        }

        var deltas: [TileDelta] = []
        for (coord, beforeData) in activeStrokeBeforeSnapshots {
            if let tex = layerTileTextures[layerID]?[coord] {
                let raw = readRawBytes(from: tex)
                try? document.tileStore.setRawTilePixels(raw, layerID: layerID, coord: coord)
            }
            let afterData = document.tileStore.compressedTile(layerID: layerID, coord: coord)
            if beforeData != afterData {
                deltas.append(TileDelta(
                    layerID: layerID,
                    coord: coord,
                    beforeCompressed: beforeData,
                    afterCompressed: afterData
                ))
            }
        }

        if !deltas.isEmpty {
            let cmd = TileMutationCommand(actionName: activeStrokeActionName, deltas: deltas)
            document.undoManager.record(cmd)
            document.markDirty()
        }

        activeStrokeBeforeSnapshots.removeAll()
        activeStrokeLayerID = nil
    }

    // MARK: - Full-Layer RGBA Read / Write (for Selection, Transform, Liquify, Filters, ColorDrop, PSD)

    public func exportLayerRGBA(layerID: UUID) -> Data {
        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let bytesPerPixel = document.canvasSpec.bitDepth.bytesPerPixel
        let fullBytesPerRow = width * bytesPerPixel
        var out = Data(count: height * fullBytesPerRow)

        let tileSize = TileMetrics.tileSize
        let tileBytesPerRow = tileSize * bytesPerPixel

        out.withUnsafeMutableBytes { dstPtr in
            guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for ty in 0..<document.canvasSpec.tileRows {
                for tx in 0..<document.canvasSpec.tileColumns {
                    let coord = TileCoordinate(x: tx, y: ty)
                    guard let tileData = readLayerTileRawData(layerID: layerID, coord: coord) else { continue }
                    let startX = tx * tileSize
                    let startY = ty * tileSize
                    let copyW = min(tileSize, width - startX)
                    let copyH = min(tileSize, height - startY)
                    tileData.withUnsafeBytes { srcPtr in
                        guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                        for row in 0..<copyH {
                            let srcOff = row * tileBytesPerRow
                            let dstOff = (startY + row) * fullBytesPerRow + startX * bytesPerPixel
                            memcpy(dstBase + dstOff, srcBase + srcOff, copyW * bytesPerPixel)
                        }
                    }
                }
            }
        }
        return out
    }

    public func applyLayerRGBA(_ rgbaData: Data, to layerID: UUID, actionName: String, selectionMask: SelectionMask? = nil) {
        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let bytesPerPixel = document.canvasSpec.bitDepth.bytesPerPixel
        let fullBytesPerRow = width * bytesPerPixel
        let tileSize = TileMetrics.tileSize
        let tileBytesPerRow = tileSize * bytesPerPixel

        var deltas: [TileDelta] = []
        var modifiedCoords: [(UUID, TileCoordinate)] = []

        rgbaData.withUnsafeBytes { srcPtr in
            guard let srcBase = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

            for ty in 0..<document.canvasSpec.tileRows {
                for tx in 0..<document.canvasSpec.tileColumns {
                    let coord = TileCoordinate(x: tx, y: ty)
                    let before = document.tileStore.compressedTile(layerID: layerID, coord: coord)
                    var existingTile = readLayerTileRawData(layerID: layerID, coord: coord) ?? Data(count: tileSize * tileBytesPerRow)

                    let startX = tx * tileSize
                    let startY = ty * tileSize
                    let copyW = min(tileSize, width - startX)
                    let copyH = min(tileSize, height - startY)

                    existingTile.withUnsafeMutableBytes { dstPtr in
                        guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                        for row in 0..<copyH {
                            for col in 0..<copyW {
                                let px = startX + col
                                let py = startY + row
                                let weight: Float = selectionMask?.alphaAt(x: px, y: py) ?? 1.0
                                if weight <= 0.001 { continue }

                                let srcOff = py * fullBytesPerRow + px * bytesPerPixel
                                let dstOff = row * tileBytesPerRow + col * bytesPerPixel

                                if weight >= 0.999 || bytesPerPixel != 4 {
                                    memcpy(dstBase + dstOff, srcBase + srcOff, bytesPerPixel)
                                } else {
                                    for c in 0..<4 {
                                        let a = Float(dstBase[dstOff + c])
                                        let b = Float(srcBase[srcOff + c])
                                        dstBase[dstOff + c] = UInt8(max(0, min(255, (a + (b - a) * weight).rounded())))
                                    }
                                }
                            }
                        }
                    }

                    try? document.tileStore.setRawTilePixels(existingTile, layerID: layerID, coord: coord)
                    let after = document.tileStore.compressedTile(layerID: layerID, coord: coord)
                    if before != after {
                        deltas.append(TileDelta(layerID: layerID, coord: coord, beforeCompressed: before, afterCompressed: after))
                        modifiedCoords.append((layerID, coord))
                    }
                }
            }
        }

        if !deltas.isEmpty {
            document.undoManager.record(TileMutationCommand(actionName: actionName, deltas: deltas))
            document.notifyTilesMutated(modifiedCoords)
        }
    }

    private func readLayerTileRawData(layerID: UUID, coord: TileCoordinate) -> Data? {
        if let tex = layerTileTextures[layerID]?[coord] {
            return readRawBytes(from: tex)
        }
        return try? document.tileStore.rawTilePixels(layerID: layerID, coord: coord)
    }

    // MARK: - Tile Texture Cache & Disk Sync

    private func getOrCreateLayerTileTexture(layerID: UUID, coord: TileCoordinate) -> MTLTexture? {
        if let existing = layerTileTextures[layerID]?[coord] {
            return existing
        }
        guard let tex = metalContext.makeTileTexture(bitDepth: document.canvasSpec.bitDepth) else {
            return nil
        }

        if let rawData = try? document.tileStore.rawTilePixels(layerID: layerID, coord: coord) {
            uploadRawBytes(rawData, to: tex)
        } else {
            clearTextureToZero(tex)
        }

        var map = layerTileTextures[layerID] ?? [:]
        map[coord] = tex
        layerTileTextures[layerID] = map
        return tex
    }

    private func existingLayerTileTexture(layerID: UUID, coord: TileCoordinate) -> MTLTexture? {
        if let cached = layerTileTextures[layerID]?[coord] {
            return cached
        }
        if document.tileStore.compressedTile(layerID: layerID, coord: coord) != nil {
            return getOrCreateLayerTileTexture(layerID: layerID, coord: coord)
        }
        return nil
    }

    private func uploadRawBytes(_ data: Data, to texture: MTLTexture) {
        let bytesPerRow = texture.width * document.canvasSpec.bitDepth.bytesPerPixel
        data.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, texture.width, texture.height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: bytesPerRow
            )
        }
    }

    private func readRawBytes(from texture: MTLTexture) -> Data {
        let bytesPerRow = texture.width * document.canvasSpec.bitDepth.bytesPerPixel
        var data = Data(count: bytesPerRow * texture.height)
        data.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            texture.getBytes(
                base,
                bytesPerRow: bytesPerRow,
                from: MTLRegionMake2D(0, 0, texture.width, texture.height),
                mipmapLevel: 0
            )
        }
        return data
    }

    private func clearTextureToZero(_ texture: MTLTexture) {
        let bytesPerRow = texture.width * document.canvasSpec.bitDepth.bytesPerPixel
        let zeros = Data(count: bytesPerRow * texture.height)
        uploadRawBytes(zeros, to: texture)
    }

    // MARK: - Layer Compositor Pass

    private func recomposeDirtyTiles(commandBuffer: MTLCommandBuffer) {
        guard !dirtyCompositeTiles.isEmpty else { return }
        let visibleLayers = document.layerStack.layers.filter { $0.isVisible && ($0.kind == .raster || $0.kind == .text) }

        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
        encoder.setComputePipelineState(metalContext.blendLayerPipeline)

        let w = metalContext.blendLayerPipeline.threadExecutionWidth
        let h = max(1, metalContext.blendLayerPipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadsPerGrid = MTLSize(width: TileMetrics.tileSize, height: TileMetrics.tileSize, depth: 1)

        for coord in dirtyCompositeTiles {
            let compTex: MTLTexture
            if let existing = compositeTileTextures[coord] {
                compTex = existing
            } else if let created = metalContext.makeTileTexture(bitDepth: document.canvasSpec.bitDepth) {
                compositeTileTextures[coord] = created
                compTex = created
            } else {
                continue
            }

            clearTextureToZero(compTex)

            for layer in visibleLayers {
                guard let layerTex = existingLayerTileTexture(layerID: layer.id, coord: coord) else { continue }
                var params = MetalLayerCompositeParams(
                    opacity: layer.opacity,
                    blendMode: layer.blendMode.shaderIndex,
                    isClipped: layer.isClippingMask ? 1 : 0
                )
                encoder.setTexture(compTex, index: 0)
                encoder.setTexture(layerTex, index: 1)
                encoder.setBytes(&params, length: MemoryLayout<MetalLayerCompositeParams>.stride, index: 0)
                encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
            }
        }

        encoder.endEncoding()
        dirtyCompositeTiles.removeAll()
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDesc = view.currentRenderPassDescriptor,
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        recomposeDirtyTiles(commandBuffer: commandBuffer)

        renderPassDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.067, green: 0.071, blue: 0.078, alpha: 1.0)
        renderPassDesc.colorAttachments[0].loadAction = .clear

        guard let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else {
            return
        }

        renderEncoder.setRenderPipelineState(metalContext.viewportRenderPipeline)
        renderEncoder.setFragmentSamplerState(metalContext.linearSampler, index: 0)

        let canvasSize = CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
        var uniforms = MetalViewportUniforms(
            mvpMatrix: viewport.buildMetalMVPMatrix(canvasSize: canvasSize, viewSize: view.bounds.size),
            backgroundColor: document.canvasSpec.backgroundColor.simd4,
            isTransparent: document.canvasSpec.isTransparentBackground ? 1 : 0,
            canvasSize: SIMD2<Float>(Float(canvasSize.width), Float(canvasSize.height))
        )
        renderEncoder.setVertexBytes(&uniforms, length: MemoryLayout<MetalViewportUniforms>.stride, index: 1)
        renderEncoder.setFragmentBytes(&uniforms, length: MemoryLayout<MetalViewportUniforms>.stride, index: 1)

        let tileSize = Float(TileMetrics.tileSize)
        let cols = document.canvasSpec.tileColumns
        let rows = document.canvasSpec.tileRows

        for ty in 0..<rows {
            for tx in 0..<cols {
                let coord = TileCoordinate(x: tx, y: ty)
                guard let tileTex = compositeTileTextures[coord] else { continue }

                let x0 = Float(tx) * tileSize
                let y0 = Float(ty) * tileSize
                let x1 = min(x0 + tileSize, Float(canvasSize.width))
                let y1 = min(y0 + tileSize, Float(canvasSize.height))
                let uMax = (x1 - x0) / tileSize
                let vMax = (y1 - y0) / tileSize

                let vertices: [SIMD4<Float>] = [
                    SIMD4<Float>(x0, y0, 0.0, 0.0),
                    SIMD4<Float>(x1, y0, uMax, 0.0),
                    SIMD4<Float>(x0, y1, 0.0, vMax),
                    SIMD4<Float>(x0, y1, 0.0, vMax),
                    SIMD4<Float>(x1, y0, uMax, 0.0),
                    SIMD4<Float>(x1, y1, uMax, vMax)
                ]

                renderEncoder.setVertexBytes(vertices, length: MemoryLayout<SIMD4<Float>>.stride * vertices.count, index: 0)
                renderEncoder.setFragmentTexture(tileTex, index: 0)
                renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }
        }

        renderEncoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Thumbnail & Flattened CGImage Export

    public func renderFlattenedCGImage(maxEdge: Int? = nil, includeBackground: Bool = true) -> CGImage? {
        if !dirtyCompositeTiles.isEmpty, let cmd = metalContext.commandQueue.makeCommandBuffer() {
            recomposeDirtyTiles(commandBuffer: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
        }

        let width = document.canvasSpec.widthPx
        let height = document.canvasSpec.heightPx
        let scale: CGFloat
        if let maxEdge, max(width, height) > maxEdge {
            scale = CGFloat(maxEdge) / CGFloat(max(width, height))
        } else {
            scale = 1.0
        }

        let outW = max(1, Int((CGFloat(width) * scale).rounded()))
        let outH = max(1, Int((CGFloat(height) * scale).rounded()))
        let colorSpace = document.canvasSpec.colorProfile.cgColorSpace

        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: outW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        if includeBackground && !document.canvasSpec.isTransparentBackground {
            let bg = document.canvasSpec.backgroundColor
            ctx.setFillColor(red: CGFloat(bg.red), green: CGFloat(bg.green), blue: CGFloat(bg.blue), alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        }

        let tileSize = TileMetrics.tileSize
        for ty in 0..<document.canvasSpec.tileRows {
            for tx in 0..<document.canvasSpec.tileColumns {
                let coord = TileCoordinate(x: tx, y: ty)
                guard let tex = compositeTileTextures[coord],
                      let tileImg = makeCGImage(from: tex, colorSpace: colorSpace) else { continue }

                let rect = CGRect(
                    x: CGFloat(tx * tileSize) * scale,
                    y: CGFloat(height - (ty + 1) * tileSize) * scale,
                    width: CGFloat(tileSize) * scale,
                    height: CGFloat(tileSize) * scale
                )
                ctx.draw(tileImg, in: rect)
            }
        }
        return ctx.makeImage()
    }

    private func makeCGImage(from texture: MTLTexture, colorSpace: CGColorSpace) -> CGImage? {
        guard document.canvasSpec.bitDepth == .eightBit else { return nil }
        let raw = readRawBytes(from: texture)
        guard let provider = CGDataProvider(data: raw as CFData) else { return nil }
        return CGImage(
            width: texture.width,
            height: texture.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: texture.width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
