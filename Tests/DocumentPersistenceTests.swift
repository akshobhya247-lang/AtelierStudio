import XCTest
@testable import AtelierStudio

final class DocumentPersistenceTests: XCTestCase {
    private var tempDir: URL!
    private var storage: DocumentStorageService!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AtelierTests_\(UUID().uuidString)", isDirectory: true)
        storage = DocumentStorageService(rootDirectory: tempDir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testCreateSaveAndReloadArtworkPreservesLayersAndSparseTiles() throws {
        let spec = CanvasSpecification(widthPx: 2048, heightPx: 1536, dpi: 300, colorProfile: .displayP3)
        let doc = ArtworkDocument.createNew(title: "Mountain Study", spec: spec)
        doc.addLayerWithUndo(name: "Ink Linework")

        let inkLayerID = doc.layerStack.layers[1].id
        let coord = TileCoordinate(x: 2, y: 1)
        var rawTile = Data(count: TileMetrics.tileSize * TileMetrics.tileSize * 4)
        rawTile[0] = 255
        rawTile[1] = 128
        rawTile[2] = 64
        rawTile[3] = 255
        try doc.tileStore.setRawTilePixels(rawTile, layerID: inkLayerID, coord: coord)

        let bundleName = "\(doc.id.uuidString).atelierdoc"
        try storage.saveDocument(doc, bundleFileName: bundleName)

        let loaded = try storage.loadDocument(from: storage.projectsDirectory.appendingPathComponent(bundleName))
        XCTAssertEqual(loaded.title, "Mountain Study")
        XCTAssertEqual(loaded.canvasSpec, spec)
        XCTAssertEqual(loaded.layerStack.layers.count, 2)
        XCTAssertEqual(loaded.layerStack.layers[1].name, "Ink Linework")

        let reloadedTile = try XCTUnwrap(loaded.tileStore.rawTilePixels(layerID: inkLayerID, coord: coord))
        XCTAssertEqual(reloadedTile.count, rawTile.count)
        XCTAssertEqual(reloadedTile[0], 255)
        XCTAssertEqual(reloadedTile[1], 128)
        XCTAssertEqual(reloadedTile[2], 64)
        XCTAssertEqual(reloadedTile[3], 255)
    }

    func testAllZeroTileRemainsSparse() throws {
        let store = SparseTileStore()
        let layerID = UUID()
        let coord = TileCoordinate(x: 0, y: 0)
        let zeros = Data(count: TileMetrics.tileSize * TileMetrics.tileSize * 4)

        try store.setRawTilePixels(zeros, layerID: layerID, coord: coord)
        XCTAssertNil(store.compressedTile(layerID: layerID, coord: coord))
    }

    func testRecoveryMarkerLifecycle() {
        let docID = UUID()
        storage.writeActiveSessionMarker(documentID: docID, bundleFileName: "sample.atelierdoc")
        let marker = storage.pendingRecoveryMarker()
        XCTAssertEqual(marker?.documentID, docID)

        storage.clearActiveSessionMarker()
        XCTAssertNil(storage.pendingRecoveryMarker())
    }
}
