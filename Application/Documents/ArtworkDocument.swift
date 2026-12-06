import Foundation
import Combine

// MARK: - Artwork Manifest (Codable Document Header)

public struct ArtworkManifest: Codable, Equatable, Sendable {
    public static let currentFormatVersion: Int = 1

    public var formatVersion: Int
    public var documentID: UUID
    public var title: String
    public var folderID: UUID?
    public var stackID: UUID?
    public var canvasSpec: CanvasSpecification
    public var layers: [LayerItem]
    public var activeLayerID: UUID?
    public var timelapseEnabled: Bool
    public var createdAt: Date
    public var modifiedAt: Date

    public init(
        formatVersion: Int = ArtworkManifest.currentFormatVersion,
        documentID: UUID = UUID(),
        title: String,
        folderID: UUID? = nil,
        stackID: UUID? = nil,
        canvasSpec: CanvasSpecification,
        layers: [LayerItem],
        activeLayerID: UUID?,
        timelapseEnabled: Bool = true,
        createdAt: Date = Date(),
        modifiedAt: Date = Date()
    ) {
        self.formatVersion = formatVersion
        self.documentID = documentID
        self.title = title
        self.folderID = folderID
        self.stackID = stackID
        self.canvasSpec = canvasSpec
        self.layers = layers
        self.activeLayerID = activeLayerID
        self.timelapseEnabled = timelapseEnabled
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

// MARK: - Sparse Tile Pixel Buffer (CPU/Disk Backing for GPU Tiles)

/// Thread-safe sparse storage for 256x256 pixel tiles per layer.
/// Empty tiles occupy zero memory and zero disk space.
public final class SparseTileStore {
    private let lock = NSLock()
    /// Compressed LZ4 tile payloads indexed by [LayerID: [TileCoordinate: Data]].
    private var compressedTiles: [UUID: [TileCoordinate: Data]] = [:]
    private var dirtyLayerTiles: [UUID: Set<TileCoordinate>] = [:]

    public init() {}

    public func setCompressedTile(_ compressedData: Data?, layerID: UUID, coord: TileCoordinate) {
        lock.lock()
        defer { lock.unlock() }
        if let compressedData {
            var layerMap = compressedTiles[layerID] ?? [:]
            layerMap[coord] = compressedData
            compressedTiles[layerID] = layerMap
        } else {
            compressedTiles[layerID]?.removeValue(forKey: coord)
        }
        var dirty = dirtyLayerTiles[layerID] ?? []
        dirty.insert(coord)
        dirtyLayerTiles[layerID] = dirty
    }

    public func compressedTile(layerID: UUID, coord: TileCoordinate) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return compressedTiles[layerID]?[coord]
    }

    public func setRawTilePixels(_ rawBytes: Data, layerID: UUID, coord: TileCoordinate) throws {
        // Check if tile is completely transparent (all zeros) to maintain sparsity.
        let isAllZero = rawBytes.withUnsafeBytes { buffer -> Bool in
            guard let ptr = buffer.baseAddress?.assumingMemoryBound(to: UInt64.self) else { return true }
            let count = buffer.count / MemoryLayout<UInt64>.size
            for i in 0..<count where ptr[i] != 0 {
                return false
            }
            return true
        }

        if isAllZero {
            setCompressedTile(nil, layerID: layerID, coord: coord)
        } else {
            let compressed = try CompressionUtility.compressLZ4(rawBytes)
            setCompressedTile(compressed, layerID: layerID, coord: coord)
        }
    }

    public func rawTilePixels(layerID: UUID, coord: TileCoordinate) throws -> Data? {
        guard let compressed = compressedTile(layerID: layerID, coord: coord) else { return nil }
        return try CompressionUtility.decompressLZ4(compressed)
    }

    public func allCoordinates(for layerID: UUID) -> [TileCoordinate] {
        lock.lock()
        defer { lock.unlock() }
        return Array(compressedTiles[layerID]?.keys ?? [:].keys)
    }

    public func duplicateLayerTiles(from sourceID: UUID, to targetID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        if let sourceMap = compressedTiles[sourceID] {
            compressedTiles[targetID] = sourceMap
            dirtyLayerTiles[targetID] = Set(sourceMap.keys)
        }
    }

    public func removeAllTiles(for layerID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        compressedTiles.removeValue(forKey: layerID)
        dirtyLayerTiles.removeValue(forKey: layerID)
    }

    public func snapshotLayerIDs() -> [UUID] {
        lock.lock()
        defer { lock.unlock() }
        return Array(compressedTiles.keys)
    }

    public func consumeDirtyCoordinates() -> [UUID: Set<TileCoordinate>] {
        lock.lock()
        defer { lock.unlock() }
        let snapshot = dirtyLayerTiles
        dirtyLayerTiles.removeAll()
        return snapshot
    }

    public func estimatedCompressedBytes() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return compressedTiles.values.reduce(0) { sum, map in
            sum + map.values.reduce(0) { $0 + $1.count }
        }
    }
}

// MARK: - Delta-Tile & Structural Undo/Redo Engine

public struct TileDelta: Sendable {
    public let layerID: UUID
    public let coord: TileCoordinate
    public let beforeCompressed: Data?
    public let afterCompressed: Data?

    public init(layerID: UUID, coord: TileCoordinate, beforeCompressed: Data?, afterCompressed: Data?) {
        self.layerID = layerID
        self.coord = coord
        self.beforeCompressed = beforeCompressed
        self.afterCompressed = afterCompressed
    }
}

public protocol DocumentCommand {
    var actionName: String { get }
    func applyUndo(on document: ArtworkDocument)
    func applyRedo(on document: ArtworkDocument)
}

public struct TileMutationCommand: DocumentCommand {
    public let actionName: String
    public let deltas: [TileDelta]

    public init(actionName: String, deltas: [TileDelta]) {
        self.actionName = actionName
        self.deltas = deltas
    }

    public func applyUndo(on document: ArtworkDocument) {
        for delta in deltas {
            document.tileStore.setCompressedTile(delta.beforeCompressed, layerID: delta.layerID, coord: delta.coord)
        }
        document.notifyTilesMutated(deltas.map { ($0.layerID, $0.coord) })
    }

    public func applyRedo(on document: ArtworkDocument) {
        for delta in deltas {
            document.tileStore.setCompressedTile(delta.afterCompressed, layerID: delta.layerID, coord: delta.coord)
        }
        document.notifyTilesMutated(deltas.map { ($0.layerID, $0.coord) })
    }
}

public struct LayerStackSnapshotCommand: DocumentCommand {
    public let actionName: String
    public let beforeLayers: [LayerItem]
    public let beforeActiveID: UUID?
    public let afterLayers: [LayerItem]
    public let afterActiveID: UUID?

    public func applyUndo(on document: ArtworkDocument) {
        document.layerStack.replaceAll(with: beforeLayers, activeID: beforeActiveID)
        document.markDirty()
    }

    public func applyRedo(on document: ArtworkDocument) {
        document.layerStack.replaceAll(with: afterLayers, activeID: afterActiveID)
        document.markDirty()
    }
}

public final class UndoHistoryManager: ObservableObject {
    @Published public private(set) var canUndo: Bool = false
    @Published public private(set) var canRedo: Bool = false
    @Published public private(set) var undoActionTitle: String?
    @Published public private(set) var redoActionTitle: String?

    private var undoStack: [DocumentCommand] = []
    private var redoStack: [DocumentCommand] = []
    private let maxHistoryDepth: Int

    public init(maxHistoryDepth: Int = 100) {
        self.maxHistoryDepth = maxHistoryDepth
    }

    public func record(_ command: DocumentCommand) {
        undoStack.append(command)
        if undoStack.count > maxHistoryDepth {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        syncFlags()
    }

    public func undo(on document: ArtworkDocument) {
        guard let command = undoStack.popLast() else { return }
        command.applyUndo(on: document)
        redoStack.append(command)
        syncFlags()
    }

    public func redo(on document: ArtworkDocument) {
        guard let command = redoStack.popLast() else { return }
        command.applyRedo(on: document)
        undoStack.append(command)
        syncFlags()
    }

    public func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
        syncFlags()
    }

    private func syncFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        undoActionTitle = undoStack.last?.actionName
        redoActionTitle = redoStack.last?.actionName
    }
}

// MARK: - ArtworkDocument Root Aggregate

public final class ArtworkDocument: ObservableObject, Identifiable {
    public let id: UUID
    @Published public var title: String
    @Published public var canvasSpec: CanvasSpecification
    @Published public var hasUnsavedChanges: Bool = false
    @Published public var lastSavedAt: Date?
    @Published public var timelapseEnabled: Bool
    public var folderID: UUID?
    public var stackID: UUID?
    public let createdAt: Date
    @Published public var modifiedAt: Date

    public let layerStack: LayerStackModel
    public let tileStore: SparseTileStore
    public let undoManager: UndoHistoryManager

    /// Broadcasts mutated (layerID, tileCoord) pairs so the Metal renderer refreshes GPU tile textures.
    public let tileInvalidationSubject = PassthroughSubject<[(UUID, TileCoordinate)], Never>()

    public init(manifest: ArtworkManifest, tileStore: SparseTileStore = SparseTileStore()) {
        self.id = manifest.documentID
        self.title = manifest.title
        self.canvasSpec = manifest.canvasSpec
        self.folderID = manifest.folderID
        self.stackID = manifest.stackID
        self.timelapseEnabled = manifest.timelapseEnabled
        self.createdAt = manifest.createdAt
        self.modifiedAt = manifest.modifiedAt
        self.layerStack = LayerStackModel(layers: manifest.layers, activeLayerID: manifest.activeLayerID)
        self.tileStore = tileStore
        self.undoManager = UndoHistoryManager()
    }

    public static func createNew(title: String, spec: CanvasSpecification, folderID: UUID? = nil) -> ArtworkDocument {
        let layer1 = LayerItem(name: "Layer 1")
        let manifest = ArtworkManifest(
            title: title,
            folderID: folderID,
            canvasSpec: spec,
            layers: [layer1],
            activeLayerID: layer1.id
        )
        return ArtworkDocument(manifest: manifest)
    }

    public func buildManifest() -> ArtworkManifest {
        ArtworkManifest(
            documentID: id,
            title: title,
            folderID: folderID,
            stackID: stackID,
            canvasSpec: canvasSpec,
            layers: layerStack.layers,
            activeLayerID: layerStack.activeLayerID,
            timelapseEnabled: timelapseEnabled,
            createdAt: createdAt,
            modifiedAt: modifiedAt
        )
    }

    public func markDirty() {
        modifiedAt = Date()
        hasUnsavedChanges = true
    }

    public func markSaved() {
        lastSavedAt = Date()
        hasUnsavedChanges = false
    }

    public func notifyTilesMutated(_ coords: [(UUID, TileCoordinate)]) {
        markDirty()
        tileInvalidationSubject.send(coords)
    }

    // MARK: - Undo-Wrapped Layer Operations

    public func addLayerWithUndo(name: String? = nil, kind: LayerKind = .raster) {
        let before = layerStack.layers
        let beforeActive = layerStack.activeLayerID
        layerStack.addLayer(name: name, kind: kind, above: beforeActive)
        let cmd = LayerStackSnapshotCommand(
            actionName: "New Layer",
            beforeLayers: before,
            beforeActiveID: beforeActive,
            afterLayers: layerStack.layers,
            afterActiveID: layerStack.activeLayerID
        )
        undoManager.record(cmd)
        markDirty()
    }

    public func duplicateLayerWithUndo(id: UUID) {
        guard let source = layerStack.layers.first(where: { $0.id == id }) else { return }
        let before = layerStack.layers
        let beforeActive = layerStack.activeLayerID
        let copy = LayerItem(
            name: "\(source.name) Copy",
            kind: source.kind,
            isVisible: source.isVisible,
            isLocked: false,
            opacity: source.opacity,
            blendMode: source.blendMode,
            isAlphaLocked: source.isAlphaLocked,
            isClippingMask: source.isClippingMask,
            isReference: false,
            isDrawingAssistEnabled: source.isDrawingAssistEnabled,
            parentGroupID: source.parentGroupID,
            textPayload: source.textPayload
        )
        let insertIdx = (layerStack.index(of: id) ?? layerStack.layers.count - 1) + 1
        layerStack.insertLayer(copy, at: insertIdx)
        tileStore.duplicateLayerTiles(from: source.id, to: copy.id)

        let cmd = LayerStackSnapshotCommand(
            actionName: "Duplicate Layer",
            beforeLayers: before,
            beforeActiveID: beforeActive,
            afterLayers: layerStack.layers,
            afterActiveID: layerStack.activeLayerID
        )
        undoManager.record(cmd)
        markDirty()
    }

    public func deleteLayerWithUndo(id: UUID) {
        guard layerStack.layers.count > 1 else { return }
        let before = layerStack.layers
        let beforeActive = layerStack.activeLayerID
        layerStack.deleteLayer(id: id)
        let cmd = LayerStackSnapshotCommand(
            actionName: "Delete Layer",
            beforeLayers: before,
            beforeActiveID: beforeActive,
            afterLayers: layerStack.layers,
            afterActiveID: layerStack.activeLayerID
        )
        undoManager.record(cmd)
        markDirty()
    }

    public func mutateLayerWithUndo(actionName: String, _ mutation: (LayerStackModel) -> Void) {
        let before = layerStack.layers
        let beforeActive = layerStack.activeLayerID
        mutation(layerStack)
        let cmd = LayerStackSnapshotCommand(
            actionName: actionName,
            beforeLayers: before,
            beforeActiveID: beforeActive,
            afterLayers: layerStack.layers,
            afterActiveID: layerStack.activeLayerID
        )
        undoManager.record(cmd)
        markDirty()
    }
}
