# AtelierStudio — Phased Development Roadmap

## Phase 1 — Application Foundation (Current Implementation Focus)
- Native iPadOS SwiftUI + UIKit + Metal Xcode project (`AtelierStudio.xcodeproj`).
- Dark charcoal studio design system & theme tokens.
- Root navigation (`Gallery` ↔ `CanvasWorkspace` ↔ `Settings`).
- Gallery & project management: create, rename, duplicate, delete, recover (Trash), multi-select, search, sort, grid/list layout, folders/stacks, metadata inspection.
- Custom Canvas Creation sheet: presets (Illustration, Social, Comic, Manga, Game Sprites, Print, Custom), physical/pixel dimensions, DPI, colour profile (sRGB / Display P3), bit depth (8/16-bit), transparent background, dynamic device-memory layer limit calculator.
- `.atelierdoc` bundle document format with atomic writes, autosave, crash recovery WAL, and sparse tile persistence.
- Basic Metal canvas rendering engine with tiled canvas textures, viewport zoom/pan/rotate/fit/flip, and live drawing + eraser + undo/redo foundation.
- Unit tests for document persistence, layer tree mutations, undo/redo, and memory calculator.

## Phase 2 — Painting Engine
- Full Metal Compute + Render brush pipeline (240Hz coalesced + predicted touches).
- Apple Pencil pressure, tilt, azimuth, hover, barrel roll, double-tap, and squeeze integration.
- Built-in Brush Library across all 25 categories with genuine procedural Shape & Grain textures.
- Smudge engine & Brush-backed Eraser tool.
- Brush Studio foundation with live stroke preview pad.

## Phase 3 — Advanced Brushes
- All 12 Brush Studio categories (Stroke Path, Stabilisation/StreamLine, Taper, Shape, Grain, Rendering, Wet Mix, Colour Dynamics, Dynamics, Apple Pencil, Properties, About).
- Wet Mix (Dilution, Charge, Attack, Pull, Wetness) compute kernel.
- Brush set management, search, favourites, recent brushes, `.atelierbrush` & Photoshop `.abr` import/export.

## Phase 4 — Layer & Editing Engine
- Complete non-destructive layer system (groups, nested hierarchy, alpha lock, layer masks, clipping masks, reference layers, 18 blend modes).
- Selection engine (freehand, rect, ellipse, polygon, automatic/colour contiguous/non-contiguous, feather, expand/contract, invert, marching ants shader).
- Transformation engine (affine, freeform, distort, perspective, mesh warp, snapping/magnetics, Liquify GPU compute).

## Phase 5 — Colour & Effects
- Colour Studio (Disc, Classic, Harmony [Complementary, Split, Analogous, Triadic, Tetradic], Value, Palettes, ASE/ACO import/export).
- GPU ColorDrop flood-fill with threshold, gap tolerance, and reference layer sampling.
- Live GPU Adjustments (HSB, Color Balance, Curves, Levels, Gradient Map) & Filters (Gaussian, Motion, Perspective Blur, Sharpen, Noise, Bloom, Halftone, Glitch, Chromatic Aberration, Vignette).
- Drawing Guides (2D, Isometric, 1/2/3-pt Perspective, Symmetry) + Drawing Assist + QuickShape geometry recognizer.

## Phase 6 — Professional Creative Features
- Vector Text layers (CoreText Unicode/Devanagari/Hindi support, custom font import, kerning/leading, rasterize).
- Reference Companion floating window with eyedropper.
- Time-lapse stroke recording & `AVAssetWriter` MP4 export.
- Animation Assist (timeline, onion skinning, loop/ping-pong/one-shot, background/foreground frames, LRU cache, GIF/APNG/MP4/Sprite Sheet export).
- Page Assist multi-page documents & PDF import/export.
- Full Import/Export codecs including layered PSD round-trip.

## Phase 7 — Advanced Features
- 3D UV-space texture painting workspace (OBJ/USDZ, PBR base colour/roughness/metallic, environment lighting).
- ICC colour profile import & CMYK soft-proofing.
- Advanced GPU tile eviction & performance profiling for 8K+ canvases.

## Phase 8 — Production Readiness
- Hardware profiling on iPad Pro / Apple Pencil Pro, VoiceOver audit, crash-recovery stress testing, and documentation polish.
