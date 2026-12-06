import SwiftUI
import UIKit
import UniformTypeIdentifiers
import simd

public struct CanvasWorkspaceView: View {
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject public var document: ArtworkDocument
    public let projectEntry: GalleryProjectEntry
    @ObservedObject public var preferences: StudioPreferences
    public let storageService: DocumentStorageService
    public let metalContext: MetalContext
    public let onExitToGallery: (ArtworkDocument) -> Void

    @StateObject private var viewport = CanvasViewportController()
    @StateObject private var brushLibrary = BrushLibraryModel()
    @StateObject private var colourModel = ColourStudioModel()
    @StateObject private var undoManagerWrapper: UndoHistoryManager

    @StateObject private var selectionEngine = SelectionEngine()
    @StateObject private var transformEngine = TransformEngine()
    @StateObject private var liquifyEngine = LiquifyEngine()
    @StateObject private var guideEngine = DrawingGuideEngine()
    @StateObject private var animationEngine = AnimationAssistEngine()
    @StateObject private var pageEngine = PageAssistEngine()
    @StateObject private var timelapseRecorder: TimelapseRecorder

    @State private var renderer: TiledCanvasRenderer?
    private let interpolator = StrokeInterpolator()
    private let adjustmentsEngine = AdjustmentsAndFiltersEngine()

    @State private var activeTool: ActivePaintingTool = .brush
    @State private var brushSizePx: Float = 18.0
    @State private var brushOpacity: Float = 1.0
    @State private var smudgeStrength: Float = 0.72
    @State private var isFullScreenHUDHidden = false
    @State private var quickShapeEnabled = true
    @State private var currentStrokePoints: [SIMD2<Float>] = []

    // Popovers & Sheets
    @State private var showBrushPopover = false
    @State private var showLayersPopover = false
    @State private var showColourPopover = false
    @State private var showAdjustmentsSheet = false
    @State private var showThreeDSheet = false
    @State private var showShortcutsSheet = false
    @State private var showReferenceWindow = false
    @State private var showQuickMenu = false
    @State private var showTextPrompt = false
    @State private var textInputValue = "AtelierStudio"
    @State private var showCanvasInfoAlert = false
    @State private var showSelectionToolbar = false
    @State private var exportURL: URL?
    @State private var showShareSheet = false
    @State private var saveStatusMessage: String = "Saved"

    private let autosaveTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    public init(
        document: ArtworkDocument,
        projectEntry: GalleryProjectEntry,
        preferences: StudioPreferences,
        storageService: DocumentStorageService,
        metalContext: MetalContext,
        onExitToGallery: @escaping (ArtworkDocument) -> Void
    ) {
        self.document = document
        self.projectEntry = projectEntry
        self.preferences = preferences
        self.storageService = storageService
        self.metalContext = metalContext
        self.onExitToGallery = onExitToGallery
        _undoManagerWrapper = StateObject(wrappedValue: document.undoManager)
        _timelapseRecorder = StateObject(wrappedValue: TimelapseRecorder(documentID: document.id))
    }

    private var currentActiveBrush: BrushDefinition {
        switch activeTool {
        case .brush: return brushLibrary.activeBrush
        case .smudge: return brushLibrary.activeSmudge
        case .eraser: return brushLibrary.activeEraser
        }
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                StudioTheme.canvasBackdrop.ignoresSafeArea()

                if let renderer {
                    MetalCanvasRepresentable(
                        renderer: renderer,
                        viewport: viewport,
                        preferences: preferences,
                        onBeginStroke: { sample in
                            handleBeginStroke(sample: sample, renderer: renderer)
                        },
                        onContinueStroke: { sample in
                            handleContinueStroke(sample: sample, renderer: renderer)
                        },
                        onEndStroke: {
                            handleEndStroke(renderer: renderer)
                        },
                        onUndo: {
                            document.undoManager.undo(on: document)
                        },
                        onRedo: {
                            document.undoManager.redo(on: document)
                        },
                        onLongPressQuickMenu: {
                            showQuickMenu = true
                        },
                        onPencilDoubleTap: {
                            handlePencilDoubleTap()
                        }
                    )
                    .ignoresSafeArea()
                }

                if guideEngine.guideType != .none {
                    DrawingGuideOverlayView(guideEngine: guideEngine, canvasSize: CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx))
                        .allowsHitTesting(false)
                }

                if !isFullScreenHUDHidden {
                    VStack(spacing: 0) {
                        topToolbar(viewSize: geo.size)
                        if showSelectionToolbar {
                            selectionActionBar
                        }
                        if transformEngine.isActive {
                            transformActionBar
                        }
                        if liquifyEngine.isActive {
                            liquifyActionBar
                        }
                        Spacer()
                        if animationEngine.isEnabled, let renderer {
                            AnimationTimelineBarView(
                                animation: animationEngine,
                                document: document,
                                renderer: renderer,
                                onExportURL: { url in
                                    exportURL = url
                                    showShareSheet = true
                                }
                            )
                        }
                    }

                    HStack {
                        leftBrushSidebar
                        Spacer()
                    }
                    .padding(.leading, 14)
                } else {
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                isFullScreenHUDHidden = false
                            } label: {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .padding(10)
                                    .background(StudioTheme.panelPrimary.opacity(0.85))
                                    .foregroundStyle(StudioTheme.textPrimary)
                                    .clipShape(Circle())
                            }
                            .padding(18)
                        }
                        Spacer()
                    }
                }

                if showReferenceWindow {
                    ReferenceCompanionView(isPresented: $showReferenceWindow, colourModel: colourModel)
                }

                if showQuickMenu {
                    QuickMenuOverlay(
                        onSelect: { action in
                            handleQuickMenuAction(action, viewSize: geo.size)
                        },
                        onDismiss: { showQuickMenu = false }
                    )
                }
            }
            .onAppear {
                if renderer == nil {
                    let r = TiledCanvasRenderer(metalContext: metalContext, document: document, viewport: viewport)
                    self.renderer = r
                    let canvasSize = CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
                    viewport.fitToScreen(canvasSize: canvasSize, viewSize: geo.size)
                    brushSizePx = brushLibrary.activeBrush.defaultSizePx
                    brushOpacity = brushLibrary.activeBrush.defaultOpacity
                    pageEngine.syncFromDocument(document)
                }
            }
        }
        .onReceive(autosaveTimer) { _ in
            if document.hasUnsavedChanges { saveNow(isAutosave: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { saveNow(isAutosave: true) }
        }
        .onChange(of: brushLibrary.selectedBrushID) { _, _ in
            if activeTool == .brush {
                brushSizePx = brushLibrary.activeBrush.defaultSizePx
                brushOpacity = brushLibrary.activeBrush.defaultOpacity
            }
        }
        .onChange(of: brushLibrary.selectedSmudgeID) { _, _ in
            if activeTool == .smudge {
                brushSizePx = brushLibrary.activeSmudge.defaultSizePx
                brushOpacity = brushLibrary.activeSmudge.defaultOpacity
            }
        }
        .onChange(of: brushLibrary.selectedEraserID) { _, _ in
            if activeTool == .eraser {
                brushSizePx = brushLibrary.activeEraser.defaultSizePx
                brushOpacity = brushLibrary.activeEraser.defaultOpacity
            }
        }
        .sheet(isPresented: $showAdjustmentsSheet) {
            if let renderer {
                AdjustmentsSheetView(
                    document: document,
                    renderer: renderer,
                    selectionMask: selectionEngine.activeMask,
                    engine: adjustmentsEngine
                )
            }
        }
        .sheet(isPresented: $showThreeDSheet) {
            ThreeDPaintingWorkspace(colourModel: colourModel)
        }
        .sheet(isPresented: $showShortcutsSheet) {
            KeyboardShortcutsSheet()
        }
        .sheet(isPresented: $showShareSheet) {
            if let exportURL {
                ActivityShareSheet(items: [exportURL])
            }
        }
        .alert("Insert Text Layer", isPresented: $showTextPrompt) {
            TextField("Text (Unicode / Multilingual)", text: $textInputValue)
            Button("Insert") {
                insertTextLayer(textInputValue)
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Canvas Information", isPresented: $showCanvasInfoAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("""
            Title: \(document.title)
            Dimensions: \(document.canvasSpec.widthPx) × \(document.canvasSpec.heightPx) px
            DPI: \(document.canvasSpec.dpi)
            Colour Profile: \(document.canvasSpec.colorProfile.rawValue)
            Bit Depth: \(document.canvasSpec.bitDepth.label)
            Layers: \(document.layerStack.layers.count)
            Time-Lapse Frames: \(timelapseRecorder.capturedFrameCount)
            Compressed Tile Store: \(String(format: "%.2f MB", Double(document.tileStore.estimatedCompressedBytes()) / (1024 * 1024)))
            """)
        }
    }

    // MARK: - Top Studio Toolbar

    private func topToolbar(viewSize: CGSize) -> some View {
        HStack(spacing: 10) {
            Button {
                saveNow(isAutosave: false) {
                    storageService.clearActiveSessionMarker()
                    onExitToGallery(document)
                }
            } label: {
                Label("Gallery", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioTheme.panelElevated)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            // Actions Menu (Add, Canvas, Guides, Share/Export, Video, 3D)
            Menu {
                Menu("Add & Canvas") {
                    Button("Insert Text Layer") { showTextPrompt = true }
                    Button("ColorDrop Fill Layer") { fillActiveLayerWithColorDrop() }
                    Button("Fit Canvas to Screen") {
                        viewport.fitToScreen(canvasSize: CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx), viewSize: viewSize)
                    }
                    Button("Zoom to 100%") { viewport.zoomToActualPixels() }
                    Button("Reset Rotation") { viewport.resetRotation() }
                    Button("Flip Horizontally") { viewport.toggleHorizontalFlip() }
                    Button(document.canvasSpec.isTransparentBackground ? "Show Background" : "Transparent Background") {
                        document.canvasSpec.isTransparentBackground.toggle()
                        document.markDirty()
                    }
                    Button("Canvas Information") { showCanvasInfoAlert = true }
                }
                Menu("Drawing Guides") {
                    ForEach(DrawingGuideType.allCases) { g in
                        Button(g.rawValue) { guideEngine.guideType = g }
                    }
                    Divider()
                    Toggle("Drawing Assist", isOn: $guideEngine.isAssistedDrawingEnabled)
                    Toggle("QuickShape", isOn: $quickShapeEnabled)
                }
                Menu("Studio Modes") {
                    Toggle("Animation Assist", isOn: $animationEngine.isEnabled)
                    Toggle("Page Assist", isOn: $pageEngine.isEnabled)
                    Toggle("Reference Companion", isOn: $showReferenceWindow)
                    Button("3D Texture Painting") { showThreeDSheet = true }
                }
                Menu("Share / Export") {
                    ForEach(ExportFormatOption.allCases) { fmt in
                        Button("Export \(fmt.rawValue)") {
                            if let renderer,
                               let url = ImportExportService.exportArtwork(document: document, renderer: renderer, format: fmt) {
                                exportURL = url
                                showShareSheet = true
                            }
                        }
                    }
                    Button("Export Multi-Page PDF") {
                        if let renderer, let url = pageEngine.exportMultiPagePDF(document: document, renderer: renderer) {
                            exportURL = url
                            showShareSheet = true
                        }
                    }
                }
                Menu("Time-Lapse") {
                    Toggle("Record Time-Lapse", isOn: $timelapseRecorder.isRecordingEnabled)
                    Button("Export Full Time-Lapse MP4") {
                        timelapseRecorder.exportTimelapseMP4 { url in
                            if let url { exportURL = url; showShareSheet = true }
                        }
                    }
                    Button("Export 30s Short Time-Lapse") {
                        timelapseRecorder.exportTimelapseMP4(shortFormMaxSeconds: 30) { url in
                            if let url { exportURL = url; showShareSheet = true }
                        }
                    }
                }
                Divider()
                Button("Save Now") { saveNow(isAutosave: false) }
                Button("Keyboard Shortcuts") { showShortcutsSheet = true }
                Button("Full-Screen Mode") { isFullScreenHUDHidden = true }
            } label: {
                Image(systemName: "wrench.and.screwdriver")
                    .padding(9)
                    .background(StudioTheme.panelElevated)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            // Adjustments & Filters
            Button {
                showAdjustmentsSheet = true
            } label: {
                Image(systemName: "wand.and.stars")
                    .padding(9)
                    .background(StudioTheme.panelElevated)
                    .foregroundStyle(StudioTheme.textPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Adjustments and Filters")

            // Selection Mode Bar
            Button {
                showSelectionToolbar.toggle()
            } label: {
                Image(systemName: "lasso")
                    .padding(9)
                    .background(showSelectionToolbar ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Selection Tools")

            // Transform & Liquify
            Menu {
                Button("Affine / Distort / Warp Transform") {
                    if let renderer, let id = document.layerStack.activeLayerID {
                        transformEngine.beginSession(layerIDs: [id], renderer: renderer)
                    }
                }
                Button("Liquify") {
                    if let renderer, let id = document.layerStack.activeLayerID {
                        liquifyEngine.beginSession(layerID: id, renderer: renderer)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left")
                    .padding(9)
                    .background((transformEngine.isActive || liquifyEngine.isActive) ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Text("\(viewport.zoomPercentage)% • \(saveStatusMessage)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(StudioTheme.textSecondary)

            Spacer()

            // Right: Brush, Smudge, Eraser, Layers, Colour
            HStack(spacing: 8) {
                Button {
                    if activeTool == .brush { showBrushPopover.toggle() } else { activeTool = .brush }
                } label: {
                    Image(systemName: "paintbrush.pointed.fill")
                        .padding(9)
                        .background(activeTool == .brush ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .popover(isPresented: $showBrushPopover) {
                    BrushLibraryView(library: brushLibrary, mode: activeTool)
                }

                Button {
                    if activeTool == .smudge { showBrushPopover.toggle() } else { activeTool = .smudge }
                } label: {
                    Image(systemName: "hand.point.up.left.fill")
                        .padding(9)
                        .background(activeTool == .smudge ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }

                Button {
                    if activeTool == .eraser { showBrushPopover.toggle() } else { activeTool = .eraser }
                } label: {
                    Image(systemName: "eraser.fill")
                        .padding(9)
                        .background(activeTool == .eraser ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }

                Button {
                    showLayersPopover.toggle()
                } label: {
                    Image(systemName: "square.3.layers.3d")
                        .padding(9)
                        .background(showLayersPopover ? StudioTheme.accentBlue : StudioTheme.panelElevated)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .popover(isPresented: $showLayersPopover) {
                    LayerPanelView(document: document, renderer: renderer) { url in
                        exportURL = url
                        showShareSheet = true
                    }
                }

                Button {
                    showColourPopover.toggle()
                } label: {
                    Circle()
                        .fill(Color(
                            red: Double(colourModel.primaryColor.red),
                            green: Double(colourModel.primaryColor.green),
                            blue: Double(colourModel.primaryColor.blue)
                        ))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().stroke(.white.opacity(0.85), lineWidth: 2))
                }
                .popover(isPresented: $showColourPopover) {
                    ColourStudioView(model: colourModel)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(StudioTheme.panelPrimary.opacity(0.92))
        .overlay(alignment: .bottom) {
            Divider().overlay(StudioTheme.borderSubtle)
        }
    }

    // MARK: - Contextual Sub-Toolbars (Selection / Transform / Liquify)

    private var selectionActionBar: some View {
        HStack(spacing: 10) {
            Picker("Mode", selection: $selectionEngine.mode) {
                ForEach(SelectionMode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 420)

            Button("Invert") {
                selectionEngine.invert(canvasWidth: document.canvasSpec.widthPx, canvasHeight: document.canvasSpec.heightPx)
            }
            Button("Feather") {
                selectionEngine.activeMask?.feather(radius: 12)
            }
            Button("Copy") {
                if let renderer, let id = document.layerStack.activeLayerID {
                    let rgba = renderer.exportLayerRGBA(layerID: id)
                    selectionEngine.copySelection(from: rgba, width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
                }
            }
            Button("Paste Layer") {
                if let renderer, let clip = selectionEngine.clipboardRGBA {
                    document.addLayerWithUndo(name: "Pasted Selection")
                    if let newID = document.layerStack.activeLayerID {
                        renderer.applyLayerRGBA(clip, to: newID, actionName: "Paste Selection")
                    }
                }
            }
            Button("Clear") { selectionEngine.clear() }
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioTheme.panelSecondary.opacity(0.95))
    }

    private var transformActionBar: some View {
        HStack(spacing: 12) {
            Picker("Mode", selection: $transformEngine.state.mode) {
                ForEach(TransformMode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            Button("Flip H") { transformEngine.state.flipHorizontal.toggle() }
            Button("Flip V") { transformEngine.state.flipVertical.toggle() }
            Button("Reset") { transformEngine.state.reset() }
            Spacer()
            Button("Cancel") { transformEngine.cancelSession() }
            Button("Apply") {
                if let renderer {
                    transformEngine.commitSession(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx, renderer: renderer)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioTheme.panelSecondary.opacity(0.95))
    }

    private var liquifyActionBar: some View {
        HStack(spacing: 12) {
            Picker("Liquify", selection: $liquifyEngine.mode) {
                ForEach(LiquifyMode.allCases) { m in Text(m.label).tag(m) }
            }
            .pickerStyle(.menu)

            HStack {
                Text("Size")
                Slider(value: $liquifyEngine.brushRadiusPx, in: 20...320).frame(width: 100)
            }
            HStack {
                Text("Strength")
                Slider(value: $liquifyEngine.strength, in: 0.1...1.0).frame(width: 100)
            }
            Spacer()
            Button("Cancel") { liquifyEngine.cancelSession() }
            Button("Apply") {
                if let renderer { liquifyEngine.commitSession(renderer: renderer) }
            }
            .buttonStyle(.borderedProminent)
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioTheme.panelSecondary.opacity(0.95))
    }

    // MARK: - Left Brush Size, Opacity & Undo/Redo Sidebar

    private var leftBrushSidebar: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("\(Int(brushSizePx.rounded()))px")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(StudioTheme.textSecondary)
                Slider(value: Binding(
                    get: { Double(brushSizePx) },
                    set: { brushSizePx = Float($0) }
                ), in: Double(currentActiveBrush.minSizePx)...Double(currentActiveBrush.maxSizePx))
                .rotationEffect(.degrees(-90))
                .frame(width: 120, height: 32)
                .padding(.vertical, 44)
                Text("Size")
                    .font(.caption2)
                    .foregroundStyle(StudioTheme.textMuted)
            }

            Divider().frame(width: 28).overlay(StudioTheme.borderSubtle)

            VStack(spacing: 4) {
                Text("\(Int((brushOpacity * 100).rounded()))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(StudioTheme.textSecondary)
                Slider(value: Binding(
                    get: { Double(brushOpacity) },
                    set: { brushOpacity = Float($0) }
                ), in: 0.01...1.0)
                .rotationEffect(.degrees(-90))
                .frame(width: 120, height: 32)
                .padding(.vertical, 44)
                Text("Opacity")
                    .font(.caption2)
                    .foregroundStyle(StudioTheme.textMuted)
            }

            Divider().frame(width: 28).overlay(StudioTheme.borderSubtle)

            Button { document.undoManager.undo(on: document) } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline)
                    .frame(width: 34, height: 34)
                    .background(StudioTheme.panelElevated)
                    .foregroundStyle(undoManagerWrapper.canUndo ? StudioTheme.textPrimary : StudioTheme.textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(!undoManagerWrapper.canUndo)

            Button { document.undoManager.redo(on: document) } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.subheadline)
                    .frame(width: 34, height: 34)
                    .background(StudioTheme.panelElevated)
                    .foregroundStyle(undoManagerWrapper.canRedo ? StudioTheme.textPrimary : StudioTheme.textMuted)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(!undoManagerWrapper.canRedo)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background(StudioTheme.panelPrimary.opacity(0.90))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(StudioTheme.borderSubtle))
    }

    // MARK: - Stroke & Tool Dispatch

    private func handleBeginStroke(sample: StrokeInputSample, renderer: TiledCanvasRenderer) -> [BrushDab] {
        guard let activeLayer = document.layerStack.activeLayer, !activeLayer.isLocked, activeLayer.kind == .raster else {
            return []
        }

        if liquifyEngine.isActive {
            liquifyEngine.applyBrushAt(center: sample.position, delta: .zero, metalContext: metalContext)
            return []
        }

        let canvasSize = CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
        guideEngine.beginAssistedStroke(at: sample.position)
        var guidedSample = sample
        guidedSample.position = guideEngine.projectAssistedPoint(sample.position, canvasSize: canvasSize)
        currentStrokePoints = [guidedSample.position]

        if activeTool == .brush { colourModel.recordUsedColor(colourModel.primaryColor) }
        renderer.beginStroke(on: activeLayer.id, actionName: currentActiveBrush.name)

        let rawDabs = interpolator.beginStroke(
            at: guidedSample,
            brush: currentActiveBrush,
            color: colourModel.primaryColor,
            sizePx: brushSizePx,
            opacity: brushOpacity
        )
        let dabs = guideEngine.replicateSymmetryDabs(rawDabs, canvasSize: canvasSize)
        renderer.stampDabs(dabs, on: activeLayer, mode: activeTool, smudgeStrength: smudgeStrength)
        return dabs
    }

    private func handleContinueStroke(sample: StrokeInputSample, renderer: TiledCanvasRenderer) -> [BrushDab] {
        guard let activeLayer = document.layerStack.activeLayer, !activeLayer.isLocked, activeLayer.kind == .raster else {
            return []
        }

        if liquifyEngine.isActive {
            let prev = currentStrokePoints.last ?? sample.position
            let delta = sample.position - prev
            currentStrokePoints.append(sample.position)
            liquifyEngine.applyBrushAt(center: sample.position, delta: delta, metalContext: metalContext)
            return []
        }

        let canvasSize = CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx)
        var guidedSample = sample
        guidedSample.position = guideEngine.projectAssistedPoint(sample.position, canvasSize: canvasSize)
        currentStrokePoints.append(guidedSample.position)

        let rawDabs = interpolator.appendSample(
            guidedSample,
            brush: currentActiveBrush,
            color: colourModel.primaryColor,
            sizePx: brushSizePx,
            opacity: brushOpacity
        )
        let dabs = guideEngine.replicateSymmetryDabs(rawDabs, canvasSize: canvasSize)
        renderer.stampDabs(dabs, on: activeLayer, mode: activeTool, smudgeStrength: smudgeStrength)
        return dabs
    }

    private func handleEndStroke(renderer: TiledCanvasRenderer) {
        if liquifyEngine.isActive {
            currentStrokePoints.removeAll()
            return
        }

        interpolator.endStroke()
        renderer.commitStroke()

        if quickShapeEnabled,
           activeTool == .brush,
           let recognized = QuickShapeRecognizer.recognize(from: currentStrokePoints),
           let activeLayer = document.layerStack.activeLayer {
            // Optional refinement ready; undo restores pre-QuickShape stroke
            let refinedPts = QuickShapeRecognizer.samplePoints(for: recognized)
            if refinedPts.count >= 2 {
                document.undoManager.undo(on: document)
                renderer.beginStroke(on: activeLayer.id, actionName: "QuickShape")
                let qsInterpolator = StrokeInterpolator()
                for (i, pt) in refinedPts.enumerated() {
                    let sample = StrokeInputSample(position: pt, pressure: 0.75)
                    let dabs = i == 0
                        ? qsInterpolator.beginStroke(at: sample, brush: currentActiveBrush, color: colourModel.primaryColor, sizePx: brushSizePx, opacity: brushOpacity)
                        : qsInterpolator.appendSample(sample, brush: currentActiveBrush, color: colourModel.primaryColor, sizePx: brushSizePx, opacity: brushOpacity)
                    renderer.stampDabs(dabs, on: activeLayer, mode: .brush)
                }
                qsInterpolator.endStroke()
                renderer.commitStroke()
            }
        }

        currentStrokePoints.removeAll()
        timelapseRecorder.recordStrokeSnapshot(renderer: renderer)
        saveStatusMessage = "Unsaved"
    }

    private func handlePencilDoubleTap() {
        switch preferences.settings.doubleTapPreference {
        case .switchEraser, .switchPrevious:
            activeTool = (activeTool == .brush) ? .eraser : .brush
        case .showColorPalette:
            showColourPopover.toggle()
        case .showQuickMenu:
            showQuickMenu.toggle()
        case .off:
            break
        }
    }

    private func handleQuickMenuAction(_ action: QuickMenuAction, viewSize: CGSize) {
        switch action {
        case .undo: document.undoManager.undo(on: document)
        case .redo: document.undoManager.redo(on: document)
        case .newLayer: document.addLayerWithUndo()
        case .clearLayer:
            if let renderer, let id = document.layerStack.activeLayerID {
                LayerOperationsService.clearLayer(layerID: id, document: document, renderer: renderer, selectionMask: selectionEngine.activeMask)
            }
        case .flipHorizontal: viewport.toggleHorizontalFlip()
        case .fitScreen:
            viewport.fitToScreen(canvasSize: CGSize(width: document.canvasSpec.widthPx, height: document.canvasSpec.heightPx), viewSize: viewSize)
        }
    }

    private func fillActiveLayerWithColorDrop() {
        guard let renderer, let id = document.layerStack.activeLayerID else { return }
        let filled = ColorDropEngine.fillEntireLayer(
            width: document.canvasSpec.widthPx,
            height: document.canvasSpec.heightPx,
            color: colourModel.primaryColor
        )
        renderer.applyLayerRGBA(filled, to: id, actionName: "ColorDrop Fill", selectionMask: selectionEngine.activeMask)
    }

    private func insertTextLayer(_ text: String) {
        guard let renderer else { return }
        let payload = TextLayerPayload(text: text, color: colourModel.primaryColor)
        let layer = document.layerStack.addLayer(name: text, kind: .text, textPayload: payload)
        let rgba = TextLayerEngine.renderTextToRGBA(
            payload: payload,
            canvasWidth: document.canvasSpec.widthPx,
            canvasHeight: document.canvasSpec.heightPx,
            colorProfile: document.canvasSpec.colorProfile
        )
        renderer.applyLayerRGBA(rgba, to: layer.id, actionName: "Insert Text")
    }

    private func saveNow(isAutosave: Bool, completion: (() -> Void)? = nil) {
        saveStatusMessage = "Saving..."
        let thumb = renderer?.renderFlattenedCGImage(maxEdge: 512)
        storageService.saveDocumentAsync(
            document,
            bundleFileName: projectEntry.bundleFileName,
            thumbnailCGImage: thumb,
            isAutosave: isAutosave
        ) { result in
            switch result {
            case .success: saveStatusMessage = "Saved"
            case .failure: saveStatusMessage = "Save Error"
            }
            completion?()
        }
    }
}

private struct DrawingGuideOverlayView: View {
    @ObservedObject var guideEngine: DrawingGuideEngine
    let canvasSize: CGSize

    var body: some View {
        Canvas { context, size in
            let color = Color.cyan.opacity(guideEngine.guideOpacity)
            let w = size.width
            let h = size.height
            switch guideEngine.guideType {
            case .symmetryVertical:
                var path = Path()
                path.move(to: CGPoint(x: w * 0.5, y: 0))
                path.addLine(to: CGPoint(x: w * 0.5, y: h))
                context.stroke(path, with: .color(color), lineWidth: 1.5)
            case .symmetryHorizontal:
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h * 0.5))
                path.addLine(to: CGPoint(x: w, y: h * 0.5))
                context.stroke(path, with: .color(color), lineWidth: 1.5)
            case .symmetryQuadrant:
                var path = Path()
                path.move(to: CGPoint(x: w * 0.5, y: 0))
                path.addLine(to: CGPoint(x: w * 0.5, y: h))
                path.move(to: CGPoint(x: 0, y: h * 0.5))
                path.addLine(to: CGPoint(x: w, y: h * 0.5))
                context.stroke(path, with: .color(color), lineWidth: 1.5)
            case .grid2D:
                let step = max(24, CGFloat(guideEngine.gridSpacingPx) * 0.5)
                var path = Path()
                for x in stride(from: 0, through: w, by: step) {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: h))
                }
                for y in stride(from: 0, through: h, by: step) {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: w, y: y))
                }
                context.stroke(path, with: .color(color.opacity(0.6)), lineWidth: 0.75)
            default:
                break
            }
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
