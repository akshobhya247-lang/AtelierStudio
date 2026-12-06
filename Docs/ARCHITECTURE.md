# AtelierStudio — Architecture & Technical Specification

> **Environment Note:** This project targets **iPadOS 17.0+** (Swift 5.9+, SwiftUI, UIKit, Metal 3, CoreGraphics/ColorSync, CoreData/Document Package). Because this workspace was authored on Windows without macOS/Xcode installed, compilation, Metal shader compilation, and on-device iPad/Apple Pencil execution must be performed on macOS with Xcode 15+.

---

## 1. Requirements Analysis & Scope

AtelierStudio is a native iPadOS digital illustration, painting, animation, and 3D texture-painting studio engineered around three foundational pillars:

1. **Low-latency GPU Painting & Brush Engine**: Custom Metal compute + render pipelines with coalesced (`coalescedTouches(for:)`) and predicted (`predictedTouches(for:)`) `UITouch` handling, 240Hz Apple Pencil Pro support (pressure, altitude/tilt, azimuth, barrel roll `rollAngle`, hover `UIHoverGestureRecognizer`, squeeze `UIPencilInteraction`), and dual-texture (Shape + Grain) tiled stroke stamping.
2. **Non-Destructive Tiled Layer Architecture**: 256×256 px (or 512×512 px) GPU-backed sparse tiles (`MTLTexture` RGBA16Float / RGBA8Unorm depending on bit depth), dirty-region tracking, LRU tile eviction to disk-backed memory-mapped blobs, alpha-lock, clipping masks, layer masks, blend modes, and delta-tile undo/redo.
3. **iPad-First Dark Charcoal Creative Studio UI**: Minimalist near-black (`#111214`) canvas framing, neutral charcoal (`#1C1D21`) floating HUDs, crisp SF Symbols + custom vector iconography, full-screen distraction-free mode, QuickMenu radial actions, and responsive portrait/landscape adaptation.

---

## 2. Modular Architecture

The codebase under `Application/` is strictly separated into independent modules with protocol boundaries so UI layers never directly mutate GPU textures and rendering engines never depend on SwiftUI views:

| Module | Path | Responsibility |
|---|---|---|
| **App** | `Application/App/` | Entry point, dependency container (`StudioContainer`), lifecycle & scene state |
| **Navigation** | `Application/Navigation/` | Root router (`Gallery` ↔ `CanvasWorkspace` ↔ `BrushStudio` ↔ `Settings`) |
| **Shared** | `Application/Shared/` | Math types (`SIMD2`, transforms), Color types, Error types, Logger, Memory budget |
| **Documents** | `Application/Documents/` | `.atelierdoc` bundle format, atomic package writes, manifest, tile serialization |
| **Persistence** | `Application/Persistence/` | Gallery index store, autosave/crash-recovery journal, user preferences |
| **Gallery** | `Application/Gallery/` | Artwork grid/list, folders, stacks, search/sort, canvas creation presets & memory calculator |
| **Metal** | `Application/Metal/` | `MTLDevice`, command queues, shader library, `MTLPixelFormat` management, texture pool |
| **Rendering** | `Application/Rendering/` | Tile manager, dirty-rect compositor, layer blending shaders, canvas viewport renderer |
| **Canvas** | `Application/Canvas/` | `MetalCanvasView` (`MTKView` + UIKit touch/gesture host), viewport transform, HUD |
| **Gestures** | `Application/Gestures/` | Apple Pencil input normalizer, coalesced/predicted sampling, pinch/pan/rotate/tap recognizers |
| **Brushes** | `Application/Brushes/` | Brush model (12 parameter groups), dual-texture stamp generator, stroke interpolator, built-in library |
| **BrushStudio** | `Application/BrushStudio/` | Live Brush Studio editor & real-time stroke preview pad |
| **Layers** | `Application/Layers/` | Non-destructive layer tree, groups, masks, blend modes, delta-tile undo commands |
| **Colour** | `Application/Colour/` | Disc, Classic, Harmony, Value, Palettes, ColorDrop flood-fill, ICC/P3/sRGB management |
| **Selection** | `Application/Selection/` | Freehand, rect, ellipse, polygon, automatic/color selection masks & marching ants shader |
| **Transform** | `Application/Transform/` | Affine, distort, perspective, mesh warp, snapping/magnetics, Liquify GPU displacement |
| **Adjustments** | `Application/Adjustments/` | Live GPU HSB, Color Balance, Curves, Levels, Gradient Map |
| **Filters** | `Application/Filters/` | MPS & custom Metal Compute Gaussian/Motion/Perspective blur, Sharpen, Noise, Bloom, Halftone, Glitch |
| **DrawingGuides** | `Application/DrawingGuides/` | 2D, Isometric, 1/2/3-point Perspective, Symmetry overlays & stroke-assist projection |
| **Text** | `Application/Text/` | CoreText Unicode vector text layers, font importer, non-destructive transform & rasterize |
| **Animation** | `Application/Animation/` | Frame timeline, onion skinning, background/foreground frames, LRU frame cache, video/GIF/APNG export |
| **Pages** | `Application/Pages/` | Multi-page storyboard container, PDF page import/export |
| **Timelapse** | `Application/Timelapse/` | Incremental keyframe/stroke video encoder via `AVAssetWriter` |
| **References** | `Application/References/` | Floating resizable reference companion with eyedropper sampling |
| **ThreeD** | `Application/ThreeD/` | SceneKit/Metal UV-space 3D model loader (OBJ/USDZ) & PBR texture painting |
| **ImportExport** | `Application/ImportExport/` | PNG/JPEG/TIFF/PSD/PDF/ABR/ASE/ACO codecs & `UIActivityViewController` sharing |
| **Settings** | `Application/Settings/` | Studio preferences, Apple Pencil curve, gestures, storage/cache tools |
| **Accessibility** | `Application/Accessibility/` | VoiceOver descriptors, Dynamic Type scaling, high-contrast tokens, haptics |
| **Resources** | `Application/Resources/` | `Info.plist`, Assets, Metal `.metal` shaders, procedural grain/shape textures |
| **Tests** | `Tests/` | XCTest unit & integration suites |

---

## 3. Technical Risks & API Limitations

| Risk / Limitation | Impact | Mitigation Strategy |
|---|---|---|
| **GPU Memory Exhaustion on Large Canvases (e.g., 8K×8K, 30+ layers)** | iPadOS Jetsam terminates app if `MTLTexture` allocations exceed ~50–65% physical RAM (`os_proc_available_memory()`). | Sparse 256×256 tile grid: empty tiles allocate zero GPU memory; inactive layer tiles evict to LZ4-compressed disk tiles via `TileCache`; Canvas Creation dynamically calculates `maxLayers` from `ProcessInfo.processInfo.physicalMemory` and `MTLDevice.recommendedMaxWorkingSetSize`. |
| **PSD Import/Export Complexity** | Adobe PSD is a proprietary binary format with undocumented adjustment/smart-object blocks. | Implement a dedicated binary PSD reader/writer supporting layered RGBA 8/16-bit channels, PackBits RLE compression, layer names, opacity, visibility, and standard blend modes; flag unsupported smart-object/vector layers as flattened fallback with warning metadata. |
| **Apple Pencil Pro API Availability (`rollAngle`, Squeeze)** | Barrel roll (`rollAngle`) and Squeeze (`UIPencilInteraction` phases) require iPadOS 17.5+ and Apple Pencil Pro hardware. | Guard with `#available(iOS 17.5, *)` and `UITouch.rollAngle` availability checks; provide configurable fallback (azimuth/tilt mapping or UI buttons) on older iPads/Pencils. |
| **Wide-Gamut & CMYK Colour Accuracy** | iPad displays are sRGB or Display P3; true subtractive CMYK requires ICC soft-proofing. | Render internal pipeline in linear extended-range `rgba16Float` (Display P3 or sRGB working space). Use `CGColorSpace` + ColorSync LUT conversion for CMYK soft-proofing and CMYK TIFF/PDF export. |
| **Simulator vs. Device Metal Performance** | iOS Simulator runs Metal over Apple Silicon/host GPU with different tile memory & lacks real Apple Pencil pressure/tilt/hover. | Use `#if targetEnvironment(simulator)` only for optional fallback capabilities; keep all touch/stylus logic on standard `UITouch` APIs so physical iPad testing exercises the exact production code path. |
| **Cross-Platform Authoring Environment** | Current authoring host is Windows (no `xcodebuild` or iPadOS SDK). | Maintain clean, self-contained Swift/Metal code, valid `.pbxproj` generated deterministically, and document explicit macOS Xcode build/test steps. |

---

## 4. Metal Rendering Pipeline

```
UITouch (240Hz coalesced + predicted)
   │
   ▼
StrokeInputEngine (Catmull-Rom + StreamLine smoothing + Pressure/Tilt curve)
   │  Generates StampVertices (pos, size, angle, opacity, flow, color, hardness, wetMix)
   ▼
Metal Brush Stamp Pass (Compute / Render into Active Layer Scratch Stroke Texture)
   ├─ Texture2D: Shape Mask (R8Unorm)
   ├─ Texture2D: Grain Pattern (R8Unorm, screen-locked or moving UV)
   └─ Blend: Stroke Accumulation (prevents self-overlapping alpha artifacts on Glaze/Normal modes)
   │
   ▼
Stroke Commit / Dirty-Tile Merge (Compute Shader)
   ├─ Snapshot pre-stroke tiles into DeltaUndoRecord (LZ4 compressed)
   └─ Composite Scratch Texture → Layer Sparse Tiles (respecting AlphaLock & SelectionMask)
   │
   ▼
Tile Compositor Pass (Bottom-to-Top Layer Tree)
   ├─ For each visible dirty tile (256×256):
   │    ├─ Apply Layer Mask & Clipping Mask
   │    └─ Execute Blend Mode kernel (18 modes: Normal, Multiply, Screen, Overlay, Hue/Sat/Color/Lum, etc.)
   └─ Output → Composite Tile Cache (Display P3 / sRGB linear RGBA16Float)
   │
   ▼
Viewport Presentation Pass (MTKView CAMetalDrawable, 120Hz ProMotion)
   ├─ Render Composite Tiles with Viewport Matrix (pan, zoom, rotation, flip)
   ├─ Render Checkerboard (transparent canvas) or Background Layer
   ├─ Render Drawing Guides / QuickShape / Selection Marching Ants / Brush Cursor Overlay
   └─ Present drawable
```

---

## 5. Document & Layer Data Structures

### `.atelierdoc` Bundle Layout (Package Directory)
```
Artwork_<UUID>.atelierdoc/
├── manifest.json            # DocumentMetadata, CanvasSpec, ColorProfile, LayerTree, AnimationSpec, Pages
├── thumbnail.png            # Quick-look gallery preview (512px max edge)
├── recovery.wal             # Write-ahead autosave journal for crash recovery
├── layers/
│   └── <LayerUUID>/
│       └── tile_<x>_<y>.lz4 # Sparse 256×256 raw pixel tiles (RGBA16F or RGBA8)
├── masks/
│   └── <MaskUUID>/
│       └── tile_<x>_<y>.lz4
├── palettes/
│   └── embedded.json
├── timelapse/
│   └── recording.mp4 + frames.idx
└── references/
    └── ref_<UUID>.png
```

### Core Data Models (Swift)
- `ArtworkDocument`: Root `Codable` + `ObservableObject` model holding `id`, `title`, `canvasSpec`, `layers`, `groups`, `pages`, `animationTimeline`, `timelapseEnabled`, `createdAt`, `modifiedAt`, `version`.
- `CanvasSpecification`: `widthPx`, `heightPx`, `dpi`, `colorProfile` (`sRGB`, `displayP3`, `cmykSoftProof`), `bitDepth` (`8`, `16`), `backgroundColor`, `isTransparentBackground`.
- `LayerNode` (enum/struct tree): `.raster(RasterLayer)`, `.group(LayerGroup)`, `.text(TextLayer)` with `id`, `name`, `isVisible`, `isLocked`, `opacity`, `blendMode`, `alphaLock`, `isClippingMask`, `isReference`, `drawingAssistEnabled`, `maskId`.
- `UndoCommand` protocol & `DeltaTileCommand`: Stores only modified `(layerID, tileCoord, beforeLZ4Data, afterLZ4Data)` — enabling 100+ undo steps on 4K×4K canvases with minimal RAM footprint.

---

## 6. Apple Pencil & Gesture Input Architecture

1. **`CanvasTouchHostingView` (`MTKView` subclass)**:
   - `isMultipleTouchEnabled = true`
   - `allowedTouchTypes = [UITouch.TouchType.pencil.rawValue as NSNumber, UITouch.TouchType.direct.rawValue as NSNumber]`
   - Extracts `event.coalescedTouches(for: touch)` for sub-frame 240Hz fidelity and `event.predictedTouches(for: touch)` for zero-perceived-latency tip rendering (predicted stamps are rendered to a transient overlay pass and discarded/replaced on the next real touch event).
2. **Input Classification**:
   - **Stylus (`touch.type == .pencil`)**: Routed immediately to `StrokeInputEngine` (`force / maximumPossibleForce`, `altitudeAngle`, `azimuthAngle(in: self)`, `rollAngle` on iPadOS 17.5+, `preciseLocation(in: self)`).
   - **Finger (`touch.type == .direct`)**: Configurable via `GesturePreferences`:
     - If `pencilOnlyDrawing == true`, single-finger touch either pans or invokes eyedropper/ignored (palm rejection).
     - Two-finger pinch/pan/rotate mapped to `ViewportController`.
     - Two-finger tap → Undo; Three-finger tap → Redo; Four-finger tap → Toggle Full-Screen HUD.
     - Long press → Eyedropper / QuickMenu radial overlay.
3. **Apple Pencil Pro & 2nd Gen**:
   - `UIPencilInteraction` delegate handles `.switchEraser`, `.switchPrevious`, `.showColorPalette`, `.showInkAttributes` (Brush Studio / QuickMenu), and squeeze actions.
   - `UIHoverGestureRecognizer` drives live dynamic brush cursor & tilt/azimuth preview before nib contact.

---

## 7. Dependencies & Required Development Tools

- **Operating System**: macOS 14.0 Sonoma or newer.
- **IDE & SDK**: Xcode 15.4+ with iPadOS 17.0+ SDK (Xcode 16+ recommended for full Apple Pencil Pro SDK).
- **Frameworks (100% Native Apple — zero third-party binary dependencies required)**:
  - `SwiftUI`, `UIKit`, `Metal`, `MetalKit`, `MetalPerformanceShaders`
  - `CoreGraphics`, `CoreImage`, `CoreText`, `ImageIO`, `UniformTypeIdentifiers`
  - `AVFoundation` (Time-lapse & MP4 export), `SceneKit` / `ModelIO` (3D painting), `Compression` (LZ4 tile compression)
- **Hardware for Full Verification**: iPad Pro / iPad Air with Apple Pencil (2nd gen or Apple Pencil Pro) and ProMotion 120Hz display.
