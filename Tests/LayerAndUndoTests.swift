import XCTest
@testable import AtelierStudio

final class LayerAndUndoTests: XCTestCase {
    func testLayerMutationsAndUndoRedo() {
        let spec = CanvasSpecification(widthPx: 1024, heightPx: 1024)
        let doc = ArtworkDocument.createNew(title: "Layer Test", spec: spec)
        XCTAssertEqual(doc.layerStack.layers.count, 1)

        doc.addLayerWithUndo(name: "Sketch")
        XCTAssertEqual(doc.layerStack.layers.count, 2)
        let sketchID = doc.layerStack.layers[1].id

        doc.mutateLayerWithUndo(actionName: "Blend Mode") { stack in
            stack.setBlendMode(id: sketchID, blendMode: .multiply)
            stack.setOpacity(id: sketchID, opacity: 0.65)
            stack.setAlphaLock(id: sketchID, enabled: true)
        }

        XCTAssertEqual(doc.layerStack.layers[1].blendMode, .multiply)
        XCTAssertEqual(doc.layerStack.layers[1].opacity, 0.65, accuracy: 0.001)
        XCTAssertTrue(doc.layerStack.layers[1].isAlphaLocked)

        doc.undoManager.undo(on: doc)
        XCTAssertEqual(doc.layerStack.layers[1].blendMode, .normal)
        XCTAssertEqual(doc.layerStack.layers[1].opacity, 1.0, accuracy: 0.001)
        XCTAssertFalse(doc.layerStack.layers[1].isAlphaLocked)

        doc.undoManager.redo(on: doc)
        XCTAssertEqual(doc.layerStack.layers[1].blendMode, .multiply)

        doc.duplicateLayerWithUndo(id: sketchID)
        XCTAssertEqual(doc.layerStack.layers.count, 3)

        doc.undoManager.undo(on: doc)
        XCTAssertEqual(doc.layerStack.layers.count, 2)
    }

    func testTileDeltaUndoAndRedoRestoresExactPixels() throws {
        let doc = ArtworkDocument.createNew(title: "Tile Undo", spec: CanvasSpecification(widthPx: 512, heightPx: 512))
        let layerID = try XCTUnwrap(doc.layerStack.activeLayerID)
        let coord = TileCoordinate(x: 0, y: 0)

        var painted = Data(count: TileMetrics.tileSize * TileMetrics.tileSize * 4)
        painted[0] = 200
        painted[3] = 255
        let compressedAfter = try CompressionUtility.compressLZ4(painted)
        doc.tileStore.setCompressedTile(compressedAfter, layerID: layerID, coord: coord)

        let cmd = TileMutationCommand(
            actionName: "Paint Stroke",
            deltas: [TileDelta(layerID: layerID, coord: coord, beforeCompressed: nil, afterCompressed: compressedAfter)]
        )
        doc.undoManager.record(cmd)

        doc.undoManager.undo(on: doc)
        XCTAssertNil(doc.tileStore.compressedTile(layerID: layerID, coord: coord))

        doc.undoManager.redo(on: doc)
        let restored = try XCTUnwrap(doc.tileStore.rawTilePixels(layerID: layerID, coord: coord))
        XCTAssertEqual(restored[0], 200)
        XCTAssertEqual(restored[3], 255)
    }
}
