import Foundation
import Combine
import CoreGraphics
import ImageIO

public enum GalleryLayoutMode: String, CaseIterable, Sendable {
    case grid = "Grid"
    case list = "List"
}

public enum GallerySortOption: String, CaseIterable, Identifiable, Sendable {
    case modifiedDescending = "Newest First"
    case nameAscending = "Name (A–Z)"
    case customOrder = "Custom Order"

    public var id: String { rawValue }
}

@MainActor
public final class GalleryViewModel: ObservableObject {
    @Published public var projects: [GalleryProjectEntry] = []
    @Published public var folders: [GalleryFolder] = []
    @Published public var stacks: [ArtworkStack] = []
    @Published public var customPresets: [CanvasPreset] = []

    @Published public var currentFolderID: UUID? = nil
    @Published public var activeStackID: UUID? = nil
    @Published public var showingTrash: Bool = false

    @Published public var layoutMode: GalleryLayoutMode = .grid
    @Published public var sortOption: GallerySortOption = .modifiedDescending
    @Published public var searchQuery: String = ""

    @Published public var isSelectionMode: Bool = false
    @Published public var selectedProjectIDs: Set<UUID> = []

    @Published public var recoveryCandidate: GalleryProjectEntry? = nil
    @Published public var errorMessage: String? = nil

    public let storageService: DocumentStorageService
    public let capabilityBudget: DeviceCapabilityBudget

    public init(
        storageService: DocumentStorageService = DocumentStorageService(),
        capabilityBudget: DeviceCapabilityBudget = DeviceCapabilityBudget()
    ) {
        self.storageService = storageService
        self.capabilityBudget = capabilityBudget
        reload()
        checkCrashRecovery()
    }

    public func reload() {
        let index = storageService.loadGalleryIndex()
        self.projects = index.projects
        self.folders = index.folders
        self.stacks = index.stacks
        self.customPresets = index.customPresets
    }

    private func persistIndex() {
        var payload = GalleryIndexPayload()
        payload.projects = projects
        payload.folders = folders
        payload.stacks = stacks
        payload.customPresets = customPresets
        do {
            try storageService.saveGalleryIndex(payload)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Filtered Collections

    public var visibleFolders: [GalleryFolder] {
        guard !showingTrash, activeStackID == nil else { return [] }
        return folders
            .filter { $0.parentFolderID == currentFolderID }
            .filter { searchQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(searchQuery) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public var visibleStacks: [ArtworkStack] {
        guard !showingTrash, activeStackID == nil else { return [] }
        return stacks
            .filter { $0.folderID == currentFolderID }
            .filter { searchQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(searchQuery) }
            .sorted { $0.customOrder < $1.customOrder }
    }

    public var visibleProjects: [GalleryProjectEntry] {
        let filtered = projects.filter { entry in
            if showingTrash {
                guard entry.isInTrash else { return false }
            } else {
                guard !entry.isInTrash else { return false }
                if let activeStackID {
                    guard entry.stackID == activeStackID else { return false }
                } else {
                    guard entry.folderID == currentFolderID && entry.stackID == nil else { return false }
                }
            }
            if !searchQuery.isEmpty {
                return entry.title.localizedCaseInsensitiveContains(searchQuery)
            }
            return true
        }

        switch sortOption {
        case .modifiedDescending:
            return filtered.sorted { $0.modifiedAt > $1.modifiedAt }
        case .nameAscending:
            return filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .customOrder:
            return filtered.sorted { $0.customOrder < $1.customOrder }
        }
    }

    public var trashCount: Int {
        projects.filter { $0.isInTrash }.count
    }

    public var currentFolderBreadcrumb: [GalleryFolder] {
        var chain: [GalleryFolder] = []
        var cursor = currentFolderID
        while let id = cursor, let folder = folders.first(where: { $0.id == id }) {
            chain.insert(folder, at: 0)
            cursor = folder.parentFolderID
        }
        return chain
    }

    // MARK: - Crash Recovery

    private func checkCrashRecovery() {
        guard let marker = storageService.pendingRecoveryMarker() else { return }
        if let entry = projects.first(where: { $0.id == marker.documentID && !$0.isInTrash }) {
            recoveryCandidate = entry
        } else {
            storageService.clearActiveSessionMarker()
        }
    }

    public func dismissRecoveryBanner() {
        recoveryCandidate = nil
        storageService.clearActiveSessionMarker()
    }

    // MARK: - Artwork Creation & Opening

    public func createArtwork(title: String, spec: CanvasSpecification) -> (ArtworkDocument, GalleryProjectEntry)? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Artwork" : title
        let doc = ArtworkDocument.createNew(title: cleanTitle, spec: spec, folderID: currentFolderID)
        doc.stackID = activeStackID
        let bundleName = "\(doc.id.uuidString).atelierdoc"

        do {
            try storageService.saveDocument(doc, bundleFileName: bundleName)
            let entry = GalleryProjectEntry(
                id: doc.id,
                title: doc.title,
                bundleFileName: bundleName,
                folderID: currentFolderID,
                stackID: activeStackID,
                customOrder: projects.count,
                widthPx: spec.widthPx,
                heightPx: spec.heightPx,
                dpi: spec.dpi,
                colorProfile: spec.colorProfile,
                bitDepth: spec.bitDepth,
                layerCount: doc.layerStack.layers.count,
                createdAt: doc.createdAt,
                modifiedAt: doc.modifiedAt,
                deletedAt: nil
            )
            projects.insert(entry, at: 0)
            persistIndex()
            return (doc, entry)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func openDocument(entry: GalleryProjectEntry) -> ArtworkDocument? {
        let url = storageService.bundleURL(for: entry)
        do {
            let doc = try storageService.loadDocument(from: url)
            storageService.writeActiveSessionMarker(documentID: doc.id, bundleFileName: entry.bundleFileName)
            return doc
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func updateEntryAfterSave(document: ArtworkDocument) {
        guard let idx = projects.firstIndex(where: { $0.id == document.id }) else { return }
        projects[idx].title = document.title
        projects[idx].widthPx = document.canvasSpec.widthPx
        projects[idx].heightPx = document.canvasSpec.heightPx
        projects[idx].dpi = document.canvasSpec.dpi
        projects[idx].colorProfile = document.canvasSpec.colorProfile
        projects[idx].bitDepth = document.canvasSpec.bitDepth
        projects[idx].layerCount = document.layerStack.layers.count
        projects[idx].modifiedAt = document.modifiedAt
        persistIndex()
    }

    // MARK: - Rename / Duplicate / Delete / Restore

    public func renameProject(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[idx].title = trimmed
        projects[idx].modifiedAt = Date()
        persistIndex()
    }

    public func duplicateProject(id: UUID) {
        guard let source = projects.first(where: { $0.id == id }) else { return }
        let newID = UUID()
        let newBundle = "\(newID.uuidString).atelierdoc"
        let newTitle = "\(source.title) Copy"
        do {
            try storageService.duplicateBundle(
                sourceFileName: source.bundleFileName,
                newFileName: newBundle,
                newTitle: newTitle,
                newID: newID
            )
            var copy = source
            copy = GalleryProjectEntry(
                id: newID,
                title: newTitle,
                bundleFileName: newBundle,
                folderID: source.folderID,
                stackID: source.stackID,
                customOrder: projects.count,
                widthPx: source.widthPx,
                heightPx: source.heightPx,
                dpi: source.dpi,
                colorProfile: source.colorProfile,
                bitDepth: source.bitDepth,
                layerCount: source.layerCount,
                createdAt: Date(),
                modifiedAt: Date(),
                deletedAt: nil
            )
            projects.insert(copy, at: 0)
            persistIndex()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func moveProjectToTrash(id: UUID) {
        guard let idx = projects.firstIndex(where: { $0.id == id }) else { return }
        do {
            try storageService.moveToTrash(entry: projects[idx])
            projects[idx].deletedAt = Date()
            selectedProjectIDs.remove(id)
            persistIndex()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func restoreProjectFromTrash(id: UUID) {
        guard let idx = projects.firstIndex(where: { $0.id == id }) else { return }
        do {
            try storageService.restoreFromTrash(entry: projects[idx])
            projects[idx].deletedAt = nil
            persistIndex()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func permanentlyDeleteProject(id: UUID) {
        guard let idx = projects.firstIndex(where: { $0.id == id }) else { return }
        do {
            try storageService.permanentlyDelete(entry: projects[idx])
            projects.remove(at: idx)
            selectedProjectIDs.remove(id)
            persistIndex()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Folders & Stacks

    public func createFolder(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let folder = GalleryFolder(name: trimmed, parentFolderID: currentFolderID)
        folders.append(folder)
        persistIndex()
    }

    public func moveProject(_ projectID: UUID, toFolder folderID: UUID?) {
        guard let idx = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[idx].folderID = folderID
        projects[idx].stackID = nil
        persistIndex()
    }

    public func createStackFromSelection(name: String = "Artwork Stack") {
        let ids = selectedProjectIDs
        guard ids.count >= 2 else { return }
        let stack = ArtworkStack(name: name, folderID: currentFolderID, customOrder: stacks.count)
        stacks.append(stack)
        for i in projects.indices where ids.contains(projects[i].id) {
            projects[i].stackID = stack.id
        }
        selectedProjectIDs.removeAll()
        isSelectionMode = false
        persistIndex()
    }

    public func renameStack(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = stacks.firstIndex(where: { $0.id == id }) else { return }
        stacks[idx].name = trimmed
        persistIndex()
    }

    public func saveCustomPreset(name: String, spec: CanvasSpecification) {
        let preset = CanvasPreset(name: name, category: .custom, spec: spec, isBuiltIn: false)
        customPresets.append(preset)
        persistIndex()
    }

    // MARK: - Import Image as New Artwork

    public func importImage(from url: URL) -> (ArtworkDocument, GalleryProjectEntry)? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            errorMessage = "Could not decode image file."
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard capabilityBudget.isSupportedCanvasSize(width: width, height: height) else {
            errorMessage = "Imported image \(width)×\(height) exceeds device Metal texture limit (\(capabilityBudget.maxTextureDimension)px)."
            return nil
        }

        let spec = CanvasSpecification(
            widthPx: width,
            heightPx: height,
            dpi: 300,
            colorProfile: .displayP3,
            bitDepth: .eightBit,
            isTransparentBackground: true
        )
        let title = url.deletingPathExtension().lastPathComponent
        guard let (doc, entry) = createArtwork(title: title, spec: spec),
              let firstLayer = doc.layerStack.layers.first else {
            return nil
        }

        // Write CGImage pixels into sparse 256x256 tiles
        populateLayer(firstLayer.id, in: doc, from: cgImage)
        try? storageService.saveDocument(doc, bundleFileName: entry.bundleFileName, thumbnailCGImage: cgImage)
        return (doc, entry)
    }

    private func populateLayer(_ layerID: UUID, in doc: ArtworkDocument, from image: CGImage) {
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        var rgba = Data(count: height * bytesPerRow)

        let colorSpace = doc.canvasSpec.colorProfile.cgColorSpace
        rgba.withUnsafeMutableBytes { ptr in
            if let ctx = CGContext(
                data: ptr.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }

        let tileSize = TileMetrics.tileSize
        let cols = doc.canvasSpec.tileColumns
        let rows = doc.canvasSpec.tileRows
        let tileBytesPerRow = tileSize * 4

        rgba.withUnsafeBytes { fullPtr in
            guard let base = fullPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for ty in 0..<rows {
                for tx in 0..<cols {
                    var tileData = Data(count: tileSize * tileBytesPerRow)
                    let startX = tx * tileSize
                    let startY = ty * tileSize
                    let copyW = min(tileSize, width - startX)
                    let copyH = min(tileSize, height - startY)

                    tileData.withUnsafeMutableBytes { dstPtr in
                        guard let dstBase = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                        for row in 0..<copyH {
                            let srcOffset = (startY + row) * bytesPerRow + startX * 4
                            let dstOffset = row * tileBytesPerRow
                            memcpy(dstBase + dstOffset, base + srcOffset, copyW * 4)
                        }
                    }
                    try? doc.tileStore.setRawTilePixels(tileData, layerID: layerID, coord: TileCoordinate(x: tx, y: ty))
                }
            }
        }
    }
}
