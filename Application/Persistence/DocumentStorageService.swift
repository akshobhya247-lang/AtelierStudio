import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// MARK: - Gallery Index & Folder Metadata

public struct GalleryFolder: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var parentFolderID: UUID?
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, parentFolderID: UUID? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.parentFolderID = parentFolderID
        self.createdAt = createdAt
    }
}

public struct ArtworkStack: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var folderID: UUID?
    public var customOrder: Int
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, folderID: UUID? = nil, customOrder: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.folderID = folderID
        self.customOrder = customOrder
        self.createdAt = createdAt
    }
}

public struct GalleryProjectEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var bundleFileName: String
    public var folderID: UUID?
    public var stackID: UUID?
    public var customOrder: Int
    public var widthPx: Int
    public var heightPx: Int
    public var dpi: Int
    public var colorProfile: ColorProfile
    public var bitDepth: CanvasBitDepth
    public var layerCount: Int
    public var createdAt: Date
    public var modifiedAt: Date
    public var deletedAt: Date?

    public var isInTrash: Bool { deletedAt != nil }

    public var dimensionsText: String {
        "\(widthPx) × \(heightPx) px"
    }
}

public struct GalleryIndexPayload: Codable, Equatable, Sendable {
    public var projects: [GalleryProjectEntry] = []
    public var folders: [GalleryFolder] = []
    public var stacks: [ArtworkStack] = []
    public var customPresets: [CanvasPreset] = []

    public init() {}
}

// MARK: - Recovery Journal Entry

public struct RecoveryMarker: Codable, Equatable, Sendable {
    public let documentID: UUID
    public let bundleFileName: String
    public let startedAt: Date
    public var lastHeartbeatAt: Date
}

// MARK: - Document Storage & Package Persistence Service

public final class DocumentStorageService {
    public let rootDirectory: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let ioQueue = DispatchQueue(label: "com.atelierstudio.storage.io", qos: .userInitiated)

    public init(rootDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.rootDirectory = docs.appendingPathComponent("AtelierStudio", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? ensureDirectoryStructure()
    }

    public var projectsDirectory: URL { rootDirectory.appendingPathComponent("Projects", isDirectory: true) }
    public var trashDirectory: URL { rootDirectory.appendingPathComponent("Trash", isDirectory: true) }
    public var indexFileURL: URL { rootDirectory.appendingPathComponent("gallery_index.json") }
    public var recoveryMarkerURL: URL { rootDirectory.appendingPathComponent("active_session_wal.json") }

    public func ensureDirectoryStructure() throws {
        try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
    }

    public func bundleURL(for entry: GalleryProjectEntry) -> URL {
        let base = entry.isInTrash ? trashDirectory : projectsDirectory
        return base.appendingPathComponent(entry.bundleFileName, isDirectory: true)
    }

    public func thumbnailURL(for entry: GalleryProjectEntry) -> URL {
        bundleURL(for: entry).appendingPathComponent("thumbnail.png")
    }

    // MARK: - Gallery Index Persistence

    public func loadGalleryIndex() -> GalleryIndexPayload {
        guard fileManager.fileExists(atPath: indexFileURL.path),
              let data = try? Data(contentsOf: indexFileURL),
              let payload = try? decoder.decode(GalleryIndexPayload.self, from: data) else {
            return GalleryIndexPayload()
        }
        return payload
    }

    public func saveGalleryIndex(_ payload: GalleryIndexPayload) throws {
        try ensureDirectoryStructure()
        let data = try encoder.encode(payload)
        try data.write(to: indexFileURL, options: [.atomic])
    }

    // MARK: - Crash Recovery WAL

    public func writeActiveSessionMarker(documentID: UUID, bundleFileName: String) {
        let marker = RecoveryMarker(
            documentID: documentID,
            bundleFileName: bundleFileName,
            startedAt: Date(),
            lastHeartbeatAt: Date()
        )
        if let data = try? encoder.encode(marker) {
            try? data.write(to: recoveryMarkerURL, options: [.atomic])
        }
    }

    public func clearActiveSessionMarker() {
        try? fileManager.removeItem(at: recoveryMarkerURL)
    }

    public func pendingRecoveryMarker() -> RecoveryMarker? {
        guard fileManager.fileExists(atPath: recoveryMarkerURL.path),
              let data = try? Data(contentsOf: recoveryMarkerURL),
              let marker = try? decoder.decode(RecoveryMarker.self, from: data) else {
            return nil
        }
        return marker
    }

    // MARK: - Save & Load .atelierdoc Package

    public func saveDocument(
        _ document: ArtworkDocument,
        bundleFileName: String,
        thumbnailCGImage: CGImage? = nil,
        isAutosave: Bool = false
    ) throws {
        try ensureDirectoryStructure()
        let targetBundleURL = projectsDirectory.appendingPathComponent(bundleFileName, isDirectory: true)
        let stagingURL = rootDirectory.appendingPathComponent(".staging_\(UUID().uuidString)", isDirectory: true)

        defer {
            try? fileManager.removeItem(at: stagingURL)
        }

        try fileManager.createDirectory(at: stagingURL, withIntermediateDirectories: true)

        // 1. Write manifest.json
        let manifest = document.buildManifest()
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: stagingURL.appendingPathComponent("manifest.json"), options: [.atomic])

        // 2. Write sparse compressed layer tiles
        let layersDir = stagingURL.appendingPathComponent("layers", isDirectory: true)
        try fileManager.createDirectory(at: layersDir, withIntermediateDirectories: true)

        for layer in manifest.layers where layer.kind == .raster || layer.kind == .text {
            let coords = document.tileStore.allCoordinates(for: layer.id)
            guard !coords.isEmpty else { continue }
            let layerDir = layersDir.appendingPathComponent(layer.id.uuidString, isDirectory: true)
            try fileManager.createDirectory(at: layerDir, withIntermediateDirectories: true)

            for coord in coords {
                if let compressed = document.tileStore.compressedTile(layerID: layer.id, coord: coord) {
                    let tileURL = layerDir.appendingPathComponent("\(coord.storageKey).lz4")
                    try compressed.write(to: tileURL, options: [.atomic])
                }
            }
        }

        // 3. Write thumbnail.png (or preserve existing thumbnail if none provided)
        let stagedThumbURL = stagingURL.appendingPathComponent("thumbnail.png")
        if let thumbnailCGImage {
            try writePNG(thumbnailCGImage, to: stagedThumbURL, colorProfile: manifest.canvasSpec.colorProfile)
        } else {
            let existingThumb = targetBundleURL.appendingPathComponent("thumbnail.png")
            if fileManager.fileExists(atPath: existingThumb.path) {
                try? fileManager.copyItem(at: existingThumb, to: stagedThumbURL)
            }
        }

        // 4. Write recovery WAL inside bundle
        let walInfo = ["autosave": isAutosave ? "true" : "false", "timestamp": ISO8601DateFormatter().string(from: Date())]
        if let walData = try? encoder.encode(walInfo) {
            try? walData.write(to: stagingURL.appendingPathComponent("recovery.wal"), options: [.atomic])
        }

        // 5. Atomically swap staging directory into final .atelierdoc package
        if fileManager.fileExists(atPath: targetBundleURL.path) {
            _ = try fileManager.replaceItemAt(targetBundleURL, withItemAt: stagingURL)
        } else {
            try fileManager.moveItem(at: stagingURL, to: targetBundleURL)
        }
    }

    public func saveDocumentAsync(
        _ document: ArtworkDocument,
        bundleFileName: String,
        thumbnailCGImage: CGImage? = nil,
        isAutosave: Bool = false,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.saveDocument(document, bundleFileName: bundleFileName, thumbnailCGImage: thumbnailCGImage, isAutosave: isAutosave)
                DispatchQueue.main.async {
                    document.markSaved()
                    completion(.success(()))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    public func loadDocument(from bundleURL: URL) throws -> ArtworkDocument {
        guard fileManager.fileExists(atPath: bundleURL.path) else {
            throw StudioError.documentNotFound(bundleURL)
        }

        let manifestURL = bundleURL.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL) else {
            throw StudioError.corruptedManifest("manifest.json missing in \(bundleURL.lastPathComponent)")
        }

        let manifest: ArtworkManifest
        do {
            manifest = try decoder.decode(ArtworkManifest.self, from: manifestData)
        } catch {
            throw StudioError.corruptedManifest(error.localizedDescription)
        }

        guard manifest.formatVersion <= ArtworkManifest.currentFormatVersion else {
            throw StudioError.unsupportedFormatVersion(manifest.formatVersion)
        }

        let tileStore = SparseTileStore()
        let layersDir = bundleURL.appendingPathComponent("layers", isDirectory: true)

        for layer in manifest.layers where layer.kind == .raster || layer.kind == .text {
            let layerDir = layersDir.appendingPathComponent(layer.id.uuidString, isDirectory: true)
            guard fileManager.fileExists(atPath: layerDir.path),
                  let files = try? fileManager.contentsOfDirectory(at: layerDir, includingPropertiesForKeys: nil) else {
                continue
            }

            for fileURL in files where fileURL.pathExtension == "lz4" {
                let stem = fileURL.deletingPathExtension().lastPathComponent
                let parts = stem.split(separator: "_")
                if parts.count == 3,
                   parts[0] == "tile",
                   let x = Int(parts[1]),
                   let y = Int(parts[2]),
                   let data = try? Data(contentsOf: fileURL) {
                    tileStore.setCompressedTile(data, layerID: layer.id, coord: TileCoordinate(x: x, y: y))
                }
            }
        }

        let doc = ArtworkDocument(manifest: manifest, tileStore: tileStore)
        doc.hasUnsavedChanges = false
        doc.lastSavedAt = manifest.modifiedAt
        return doc
    }

    // MARK: - Duplicate, Trash & Recovery

    public func duplicateBundle(sourceFileName: String, newFileName: String, newTitle: String, newID: UUID) throws {
        let sourceURL = projectsDirectory.appendingPathComponent(sourceFileName, isDirectory: true)
        let loaded = try loadDocument(from: sourceURL)
        let manifest = ArtworkManifest(
            documentID: newID,
            title: newTitle,
            folderID: loaded.folderID,
            stackID: loaded.stackID,
            canvasSpec: loaded.canvasSpec,
            layers: loaded.layerStack.layers,
            activeLayerID: loaded.layerStack.activeLayerID,
            timelapseEnabled: loaded.timelapseEnabled,
            createdAt: Date(),
            modifiedAt: Date()
        )
        let clonedDoc = ArtworkDocument(manifest: manifest, tileStore: loaded.tileStore)
        try saveDocument(clonedDoc, bundleFileName: newFileName)
    }

    public func moveToTrash(entry: GalleryProjectEntry) throws {
        let src = projectsDirectory.appendingPathComponent(entry.bundleFileName, isDirectory: true)
        let dst = trashDirectory.appendingPathComponent(entry.bundleFileName, isDirectory: true)
        if fileManager.fileExists(atPath: src.path) {
            if fileManager.fileExists(atPath: dst.path) {
                try fileManager.removeItem(at: dst)
            }
            try fileManager.moveItem(at: src, to: dst)
        }
    }

    public func restoreFromTrash(entry: GalleryProjectEntry) throws {
        let src = trashDirectory.appendingPathComponent(entry.bundleFileName, isDirectory: true)
        let dst = projectsDirectory.appendingPathComponent(entry.bundleFileName, isDirectory: true)
        if fileManager.fileExists(atPath: src.path) {
            if fileManager.fileExists(atPath: dst.path) {
                try fileManager.removeItem(at: dst)
            }
            try fileManager.moveItem(at: src, to: dst)
        }
    }

    public func permanentlyDelete(entry: GalleryProjectEntry) throws {
        let target = bundleURL(for: entry)
        if fileManager.fileExists(atPath: target.path) {
            try fileManager.removeItem(at: target)
        }
    }

    // MARK: - PNG Helper

    private func writePNG(_ image: CGImage, to url: URL, colorProfile: ColorProfile) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw StudioError.diskWriteFailed("Unable to create PNG destination.")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw StudioError.diskWriteFailed("Unable to finalize thumbnail PNG.")
        }
    }
}
