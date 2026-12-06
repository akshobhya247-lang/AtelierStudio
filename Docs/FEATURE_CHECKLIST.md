# AtelierStudio — Feature Status Checklist

Statuses strictly follow rule 30:
- `Not started`
- `In progress`
- `Implemented` *(Swift/Metal source implemented; ready for macOS Xcode / GitHub Actions `.ipa` build & iPad testing)*
- `Tested`
- `Verified` *(only after execution on Xcode / physical iPad hardware)*

| Area | Feature | Status | Notes |
|---|---|---|---|
| **CI / Build** | GitHub Actions `.ipa` Build & XCTest Workflow | Implemented | `.github/workflows/build-ipa.yml` + `WINDOWS_TO_IPAD_INSTALL.md` |
| **Foundation** | Native iPadOS Xcode Project (`AtelierStudio.xcodeproj` + `project.yml`) | Implemented | Validated pbxproj references, Info.plist, entitlements, Assets.xcassets |
| **Foundation** | Dark Charcoal Studio Design System & Root Navigation | Implemented | `StudioTheme.swift`, `RootNavigationView.swift` |
| **Gallery** | Grid/List, Search, Sort, Folders, Stacks, Trash/Recovery, Metadata | Implemented | `GalleryView.swift`, `GalleryViewModel.swift` |
| **Gallery** | Canvas Creation & Dynamic Memory Layer Limit | Implemented | `CanvasCreationSheet.swift`, `DeviceCapabilityBudget` |
| **Documents** | `.atelierdoc` Bundle, Atomic Writes, Autosave & Recovery WAL | Implemented | `ArtworkDocument.swift`, `DocumentStorageService.swift` |
| **Rendering** | Metal Sparse Tile Engine, Viewport Zoom/Pan/Rotate/Fit/Flip | Implemented | `MetalContext.swift`, `TiledCanvasRenderer.swift`, `StudioShaders.metal` |
| **Input** | Apple Pencil Coalesced Touches, Pressure/Tilt/Roll, Gestures & QuickMenu | Implemented | `StudioMetalCanvasUIView`, `PencilInputNormalizer.swift`, `QuickMenuView.swift` |
| **Brushes** | Dual-Shape/Grain Metal Compute, Wet Mix, 25 Categories, 12-Tab Studio, `.abr` | Implemented | `BrushModels.swift`, `StrokeInterpolator.swift`, `BrushStudioView.swift`, `BrushImportExportService.swift` |
| **Tools** | Brush, GPU Directional Smudge, Brush-Backed Eraser | Implemented | `brushStampCompute`, `smudgeStampCompute`, `CanvasWorkspaceView.swift` |
| **Layers** | 18 Blend Modes, Alpha Lock, Clipping, Reference, Merge Down, Flatten, Export | Implemented | `LayerModels.swift`, `LayerPanelView.swift`, `LayerOperationsService.swift` |
| **History** | Delta-Tile & Layer Stack Undo / Redo Engine | Implemented | `TileMutationCommand` + `LayerStackSnapshotCommand` |
| **Colour** | Classic, Harmony, Values (RGB/HEX), Palettes, ASE/ACO, ColorDrop | Implemented | `ColourStudioView.swift`, `ColorDropEngine.swift`, `PaletteCodecService.swift` |
| **Selection** | Freehand, Rect, Ellipse, Polygon, Auto/Colour, Invert, Feather, Copy/Paste | Implemented | `SelectionEngine.swift` |
| **Transform** | Uniform, Freeform, Distort, Perspective, Flip & GPU Liquify (8 modes) | Implemented | `TransformEngine.swift`, `LiquifyEngine.swift`, `liquifyCompute` |
| **Effects** | Live GPU Adjustments & Filters (HSB, Curves, Levels, Blurs, Bloom, Glitch, etc.) | Implemented | `AdjustmentsAndFiltersEngine.swift`, `AdjustmentsSheetView.swift` |
| **Guides** | QuickShape (Line/Circle/Ellipse/Rect/Triangle) & 2D/Iso/Perspective/Symmetry | Implemented | `DrawingGuideEngine.swift`, `QuickShapeRecognizer` |
| **Text** | Editable Unicode/Multilingual Text Layers, Custom Fonts & Rasterise | Implemented | `TextLayerEngine.swift` |
| **Animation** | Animation Assist Timeline, Onion Skin, GIF/APNG/MP4/Sprite Sheet Export | Implemented | `AnimationAssistEngine.swift`, `AnimationTimelineBarView.swift` |
| **Pages** | Page Assist Multi-Page Documents & PDF Import/Export | Implemented | `PageAssistEngine.swift` |
| **Timelapse** | Incremental Stroke Time-Lapse Recorder & MP4 Export | Implemented | `TimelapseRecorder.swift` |
| **Reference** | Floating Resizable Reference Companion with Eyedropper | Implemented | `ReferenceCompanionView.swift` |
| **3D** | OBJ/USDZ UV Texture Painting, PBR Maps & Lighting Workspace | Implemented | `ThreeDPaintingWorkspace.swift` |
| **Import/Export** | PNG, Transparent PNG, JPEG, TIFF, PDF, Layered PSD, Share Sheet | Implemented | `ImportExportService.swift` |
| **Settings** | Persistent Apple Pencil, Gestures, Autosave, Accessibility & Shortcuts | Implemented | `StudioPreferences.swift`, `SettingsView.swift`, `KeyboardShortcutsSheet` |
| **QA** | XCTest Unit Suites (4 Test Files) | Implemented | `Tests/*.swift`; runs automatically in GitHub Actions `macos-15` |
