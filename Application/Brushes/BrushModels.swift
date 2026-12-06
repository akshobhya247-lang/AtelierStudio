import Foundation
import Combine
import simd

public enum BrushCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case sketching = "Sketching"
    case graphite = "Graphite"
    case charcoal = "Charcoal"
    case inking = "Inking"
    case technical = "Technical"
    case calligraphy = "Calligraphy"
    case markers = "Markers"
    case airbrush = "Airbrushing"
    case softBrushes = "Soft Brushes"
    case hardBrushes = "Hard Brushes"
    case acrylic = "Acrylic"
    case oil = "Oil"
    case watercolour = "Watercolour"
    case gouache = "Gouache"
    case dryBrush = "Dry Brush"
    case textures = "Textures"
    case grain = "Grain"
    case stamps = "Stamps"
    case patterns = "Patterns"
    case smudge = "Smudge"
    case erasers = "Erasers"
    case pixelArt = "Pixel Art"
    case specialFX = "Special FX"
    case backgrounds = "Backgrounds"
    case custom = "Custom"

    public var id: String { rawValue }
}

public enum BrushShapeKind: UInt32, Codable, CaseIterable, Sendable {
    case round = 0
    case textured = 1
    case chisel = 2
}

public struct BrushSet: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
    }
}

public struct BrushDefinition: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var author: String
    public var notes: String
    public var category: BrushCategory
    public var customSetID: UUID?
    public var isFavorite: Bool

    // A. Stroke Path
    public var spacing: Float         // 0.01 ... 1.5
    public var jitter: Float          // 0 ... 1
    public var fallOff: Float         // 0 ... 1

    // B. Stabilisation
    public var streamline: Float      // 0 ... 1
    public var stabilisation: Float   // 0 ... 1
    public var motionFiltering: Float // 0 ... 1

    // C. Taper
    public var startTaper: Float      // 0 ... 1
    public var endTaper: Float        // 0 ... 1
    public var taperSize: Float       // 0 ... 1
    public var taperOpacity: Float    // 0 ... 1

    // D. Shape
    public var shapeKind: BrushShapeKind
    public var hardness: Float        // 0 ... 1
    public var shapeRotationFollowsStroke: Bool
    public var shapeScatter: Float    // 0 ... 1
    public var shapeCount: Int        // 1 ... 8

    // E. Grain
    public var grainScale: Float      // 0.25 ... 4.0
    public var grainDepth: Float      // 0 ... 1
    public var grainContrast: Float   // 0 ... 1

    // F. Rendering & Wet Mix
    public var flow: Float            // 0.01 ... 1.0
    public var wetMixDilution: Float  // 0 ... 1
    public var wetMixCharge: Float    // 0 ... 1
    public var wetMixPull: Float      // 0 ... 1

    // G. Colour Dynamics
    public var hueJitter: Float       // 0 ... 1
    public var saturationJitter: Float
    public var brightnessJitter: Float

    // H. Apple Pencil Dynamics
    public var pressureSizeResponse: Float    // 0 ... 1
    public var pressureOpacityResponse: Float // 0 ... 1
    public var pressureFlowResponse: Float    // 0 ... 1
    public var tiltSizeResponse: Float        // 0 ... 1
    public var tiltAngleAffectsRotation: Bool
    public var barrelRollEnabled: Bool

    // I. Properties (Bounds)
    public var minSizePx: Float
    public var maxSizePx: Float
    public var defaultSizePx: Float
    public var minOpacity: Float
    public var maxOpacity: Float
    public var defaultOpacity: Float

    public init(
        id: UUID = UUID(),
        name: String,
        author: String = "AtelierStudio",
        notes: String = "",
        category: BrushCategory,
        customSetID: UUID? = nil,
        isFavorite: Bool = false,
        spacing: Float = 0.08,
        jitter: Float = 0.0,
        fallOff: Float = 0.0,
        streamline: Float = 0.25,
        stabilisation: Float = 0.15,
        motionFiltering: Float = 0.1,
        startTaper: Float = 0.0,
        endTaper: Float = 0.0,
        taperSize: Float = 0.5,
        taperOpacity: Float = 0.3,
        shapeKind: BrushShapeKind = .round,
        hardness: Float = 0.85,
        shapeRotationFollowsStroke: Bool = true,
        shapeScatter: Float = 0.0,
        shapeCount: Int = 1,
        grainScale: Float = 1.0,
        grainDepth: Float = 0.0,
        grainContrast: Float = 0.5,
        flow: Float = 1.0,
        wetMixDilution: Float = 0.0,
        wetMixCharge: Float = 0.5,
        wetMixPull: Float = 0.3,
        hueJitter: Float = 0.0,
        saturationJitter: Float = 0.0,
        brightnessJitter: Float = 0.0,
        pressureSizeResponse: Float = 0.85,
        pressureOpacityResponse: Float = 0.2,
        pressureFlowResponse: Float = 0.1,
        tiltSizeResponse: Float = 0.3,
        tiltAngleAffectsRotation: Bool = false,
        barrelRollEnabled: Bool = true,
        minSizePx: Float = 2.0,
        maxSizePx: Float = 320.0,
        defaultSizePx: Float = 24.0,
        minOpacity: Float = 0.05,
        maxOpacity: Float = 1.0,
        defaultOpacity: Float = 1.0
    ) {
        self.id = id
        self.name = name
        self.author = author
        self.notes = notes
        self.category = category
        self.customSetID = customSetID
        self.isFavorite = isFavorite
        self.spacing = spacing
        self.jitter = jitter
        self.fallOff = fallOff
        self.streamline = streamline
        self.stabilisation = stabilisation
        self.motionFiltering = motionFiltering
        self.startTaper = startTaper
        self.endTaper = endTaper
        self.taperSize = taperSize
        self.taperOpacity = taperOpacity
        self.shapeKind = shapeKind
        self.hardness = hardness
        self.shapeRotationFollowsStroke = shapeRotationFollowsStroke
        self.shapeScatter = shapeScatter
        self.shapeCount = max(1, min(8, shapeCount))
        self.grainScale = grainScale
        self.grainDepth = grainDepth
        self.grainContrast = grainContrast
        self.flow = flow
        self.wetMixDilution = wetMixDilution
        self.wetMixCharge = wetMixCharge
        self.wetMixPull = wetMixPull
        self.hueJitter = hueJitter
        self.saturationJitter = saturationJitter
        self.brightnessJitter = brightnessJitter
        self.pressureSizeResponse = pressureSizeResponse
        self.pressureOpacityResponse = pressureOpacityResponse
        self.pressureFlowResponse = pressureFlowResponse
        self.tiltSizeResponse = tiltSizeResponse
        self.tiltAngleAffectsRotation = tiltAngleAffectsRotation
        self.barrelRollEnabled = barrelRollEnabled
        self.minSizePx = minSizePx
        self.maxSizePx = maxSizePx
        self.defaultSizePx = defaultSizePx
        self.minOpacity = minOpacity
        self.maxOpacity = maxOpacity
        self.defaultOpacity = defaultOpacity
    }
}

@MainActor
public final class BrushLibraryModel: ObservableObject {
    @Published public var brushes: [BrushDefinition]
    @Published public var customSets: [BrushSet] = []
    @Published public var selectedBrushID: UUID
    @Published public var selectedEraserID: UUID
    @Published public var selectedSmudgeID: UUID
    @Published public var recentBrushIDs: [UUID] = []
    @Published public var searchQuery: String = ""

    private var defaultTemplatesByID: [UUID: BrushDefinition] = [:]

    public init(brushes: [BrushDefinition] = BrushLibraryModel.defaultBrushes) {
        self.brushes = brushes
        for b in brushes {
            defaultTemplatesByID[b.id] = b
        }
        self.selectedBrushID = brushes.first(where: { $0.category == .inking })?.id ?? brushes[0].id
        self.selectedEraserID = brushes.first(where: { $0.category == .erasers })?.id ?? brushes[0].id
        self.selectedSmudgeID = brushes.first(where: { $0.category == .smudge })?.id ?? brushes[0].id
    }

    public var activeBrush: BrushDefinition {
        brushes.first { $0.id == selectedBrushID } ?? brushes[0]
    }

    public var activeEraser: BrushDefinition {
        brushes.first { $0.id == selectedEraserID } ?? brushes[0]
    }

    public var activeSmudge: BrushDefinition {
        brushes.first { $0.id == selectedSmudgeID } ?? brushes[0]
    }

    public func selectBrush(_ id: UUID) {
        selectedBrushID = id
        recentBrushIDs.removeAll { $0 == id }
        recentBrushIDs.insert(id, at: 0)
        if recentBrushIDs.count > 12 {
            recentBrushIDs.removeLast()
        }
    }

    public func updateBrush(_ updated: BrushDefinition) {
        if let idx = brushes.firstIndex(where: { $0.id == updated.id }) {
            brushes[idx] = updated
        }
    }

    public func resetBrush(_ id: UUID) {
        guard let template = defaultTemplatesByID[id] else { return }
        updateBrush(template)
    }

    public func toggleFavorite(_ id: UUID) {
        guard let idx = brushes.firstIndex(where: { $0.id == id }) else { return }
        brushes[idx].isFavorite.toggle()
    }

    public func createBrushSet(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        customSets.append(BrushSet(name: trimmed, isBuiltIn: false))
    }

    public func renameBrushSet(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = customSets.firstIndex(where: { $0.id == id }) else { return }
        customSets[idx].name = trimmed
    }

    public func deleteBrushSet(id: UUID) {
        customSets.removeAll { $0.id == id }
        for i in brushes.indices where brushes[i].customSetID == id {
            brushes[i].customSetID = nil
        }
    }

    @discardableResult
    public func duplicateBrush(_ id: UUID) -> BrushDefinition? {
        guard let source = brushes.first(where: { $0.id == id }) else { return nil }
        var copy = source
        copy = BrushDefinition(
            id: UUID(),
            name: "\(source.name) Copy",
            author: source.author,
            notes: source.notes,
            category: .custom,
            spacing: source.spacing,
            jitter: source.jitter,
            fallOff: source.fallOff,
            streamline: source.streamline,
            stabilisation: source.stabilisation,
            motionFiltering: source.motionFiltering,
            startTaper: source.startTaper,
            endTaper: source.endTaper,
            taperSize: source.taperSize,
            taperOpacity: source.taperOpacity,
            shapeKind: source.shapeKind,
            hardness: source.hardness,
            shapeRotationFollowsStroke: source.shapeRotationFollowsStroke,
            shapeScatter: source.shapeScatter,
            shapeCount: source.shapeCount,
            grainScale: source.grainScale,
            grainDepth: source.grainDepth,
            grainContrast: source.grainContrast,
            flow: source.flow,
            wetMixDilution: source.wetMixDilution,
            wetMixCharge: source.wetMixCharge,
            wetMixPull: source.wetMixPull,
            hueJitter: source.hueJitter,
            saturationJitter: source.saturationJitter,
            brightnessJitter: source.brightnessJitter,
            pressureSizeResponse: source.pressureSizeResponse,
            pressureOpacityResponse: source.pressureOpacityResponse,
            pressureFlowResponse: source.pressureFlowResponse,
            tiltSizeResponse: source.tiltSizeResponse,
            tiltAngleAffectsRotation: source.tiltAngleAffectsRotation,
            barrelRollEnabled: source.barrelRollEnabled,
            minSizePx: source.minSizePx,
            maxSizePx: source.maxSizePx,
            defaultSizePx: source.defaultSizePx,
            minOpacity: source.minOpacity,
            maxOpacity: source.maxOpacity,
            defaultOpacity: source.defaultOpacity
        )
        brushes.append(copy)
        selectedBrushID = copy.id
        return copy
    }

    public func importBrushes(_ imported: [BrushDefinition]) {
        brushes.append(contentsOf: imported)
        if let first = imported.first {
            selectBrush(first.id)
        }
    }

    nonisolated public static let defaultBrushes: [BrushDefinition] = [
        BrushDefinition(name: "2B Sketch Pencil", notes: "Loose gesture sketching pencil.", category: .sketching, spacing: 0.05, streamline: 0.12, shapeKind: .textured, hardness: 0.62, grainScale: 0.85, grainDepth: 0.52, flow: 0.85, pressureSizeResponse: 0.55, pressureOpacityResponse: 0.65, tiltSizeResponse: 0.85, defaultSizePx: 14),
        BrushDefinition(name: "HB Graphite Pencil", notes: "Balanced graphite pencil with tooth.", category: .graphite, spacing: 0.05, streamline: 0.15, shapeKind: .textured, hardness: 0.68, grainScale: 0.9, grainDepth: 0.60, flow: 0.88, pressureSizeResponse: 0.55, pressureOpacityResponse: 0.65, tiltSizeResponse: 0.85, defaultSizePx: 14),
        BrushDefinition(name: "6B Soft Charcoal", notes: "Velvety charcoal stick sensitive to tilt.", category: .charcoal, spacing: 0.06, jitter: 0.08, streamline: 0.10, shapeKind: .textured, hardness: 0.42, grainScale: 1.5, grainDepth: 0.82, flow: 0.80, pressureSizeResponse: 0.70, pressureOpacityResponse: 0.75, tiltSizeResponse: 0.95, defaultSizePx: 42),
        BrushDefinition(name: "Studio Technical Pen", notes: "Crisp line-art pen with StreamLine.", category: .inking, spacing: 0.04, streamline: 0.55, stabilisation: 0.35, shapeKind: .round, hardness: 0.96, flow: 1.0, pressureSizeResponse: 0.90, pressureOpacityResponse: 0.05, tiltSizeResponse: 0.0, defaultSizePx: 12),
        BrushDefinition(name: "Manga G-Pen", notes: "Expressive variable-width comic nib.", category: .technical, spacing: 0.035, streamline: 0.45, startTaper: 0.25, endTaper: 0.35, shapeKind: .round, hardness: 0.98, flow: 1.0, pressureSizeResponse: 1.0, pressureOpacityResponse: 0.0, defaultSizePx: 18),
        BrushDefinition(name: "Chisel Calligraphy Nib", notes: "Angled nib tracking azimuth & barrel roll.", category: .calligraphy, spacing: 0.04, streamline: 0.40, shapeKind: .chisel, hardness: 0.94, shapeRotationFollowsStroke: true, flow: 0.95, pressureSizeResponse: 0.70, tiltAngleAffectsRotation: true, defaultSizePx: 30),
        BrushDefinition(name: "Alcohol Copic Marker", notes: "Semi-transparent chisel marker with glaze build.", category: .markers, spacing: 0.05, streamline: 0.25, shapeKind: .chisel, hardness: 0.85, flow: 0.55, wetMixDilution: 0.15, tiltAngleAffectsRotation: true, defaultSizePx: 38),
        BrushDefinition(name: "Soft Studio Airbrush", notes: "Ultra-soft gradient spray.", category: .airbrush, spacing: 0.06, streamline: 0.15, shapeKind: .round, hardness: 0.05, flow: 0.32, pressureSizeResponse: 0.45, pressureOpacityResponse: 0.85, defaultSizePx: 110),
        BrushDefinition(name: "Soft Blend Round", notes: "Smooth low-hardness shading brush.", category: .softBrushes, spacing: 0.06, streamline: 0.20, shapeKind: .round, hardness: 0.20, flow: 0.60, defaultSizePx: 64),
        BrushDefinition(name: "Hard Round Painter", notes: "Opaque blocking brush for concept art.", category: .hardBrushes, spacing: 0.06, streamline: 0.20, shapeKind: .round, hardness: 0.90, flow: 0.95, pressureSizeResponse: 0.75, pressureOpacityResponse: 0.35, defaultSizePx: 48),
        BrushDefinition(name: "Heavy Body Acrylic", notes: "Textured impasto acrylic stroke.", category: .acrylic, spacing: 0.06, streamline: 0.18, shapeKind: .chisel, hardness: 0.76, grainScale: 1.4, grainDepth: 0.45, flow: 0.92, wetMixDilution: 0.22, wetMixCharge: 0.8, defaultSizePx: 52),
        BrushDefinition(name: "Impasto Oil Flat", notes: "Pigment-mixing wet oil brush.", category: .oil, spacing: 0.07, streamline: 0.20, shapeKind: .chisel, hardness: 0.70, grainScale: 1.6, grainDepth: 0.50, flow: 0.88, wetMixDilution: 0.55, wetMixCharge: 0.65, wetMixPull: 0.6, defaultSizePx: 58),
        BrushDefinition(name: "Watercolour Wash", notes: "Translucent wet wash with paper tooth.", category: .watercolour, spacing: 0.08, streamline: 0.18, shapeKind: .textured, hardness: 0.28, grainScale: 1.8, grainDepth: 0.65, flow: 0.45, wetMixDilution: 0.65, wetMixCharge: 0.45, defaultSizePx: 76),
        BrushDefinition(name: "Gouache Flat", notes: "Matte painterly chisel stroke.", category: .gouache, spacing: 0.07, streamline: 0.22, shapeKind: .chisel, hardness: 0.80, grainScale: 1.2, grainDepth: 0.35, flow: 0.90, wetMixCharge: 0.75, defaultSizePx: 54),
        BrushDefinition(name: "Dry Sumi Bristle", notes: "Broken dry bristle texture.", category: .dryBrush, spacing: 0.08, jitter: 0.14, shapeKind: .textured, hardness: 0.78, grainScale: 0.7, grainDepth: 0.85, flow: 0.78, defaultSizePx: 46),
        BrushDefinition(name: "Concrete & Stone", notes: "Organic surface texture stamp.", category: .textures, spacing: 0.18, jitter: 0.25, shapeKind: .textured, hardness: 0.55, grainScale: 2.2, grainDepth: 0.88, flow: 0.65, defaultSizePx: 95),
        BrushDefinition(name: "Fine Film Grain", notes: "Subtle atmospheric stipple grain.", category: .grain, spacing: 0.22, jitter: 0.35, shapeKind: .textured, hardness: 0.35, grainScale: 0.6, grainDepth: 0.92, flow: 0.40, defaultSizePx: 120),
        BrushDefinition(name: "Foliage Cluster Stamp", notes: "Scattered organic dab stamp with hue jitter.", category: .stamps, spacing: 0.48, jitter: 0.45, shapeKind: .textured, hardness: 0.82, shapeScatter: 0.55, shapeCount: 3, grainDepth: 0.40, hueJitter: 0.08, brightnessJitter: 0.12, defaultSizePx: 68),
        BrushDefinition(name: "Crosshatch Pattern", notes: "Directional hatching stroke.", category: .patterns, spacing: 0.14, shapeKind: .chisel, hardness: 0.88, grainScale: 0.8, grainDepth: 0.70, flow: 0.82, defaultSizePx: 36),
        BrushDefinition(name: "Soft Finger Smudge", notes: "Smooth pigment smearing blender.", category: .smudge, spacing: 0.05, streamline: 0.15, shapeKind: .round, hardness: 0.25, flow: 0.75, wetMixPull: 0.75, defaultSizePx: 54),
        BrushDefinition(name: "Painterly Rake Smudge", notes: "Textured bristle smear for oil blending.", category: .smudge, spacing: 0.06, shapeKind: .textured, hardness: 0.65, grainScale: 1.2, grainDepth: 0.60, flow: 0.85, wetMixPull: 0.82, defaultSizePx: 44),
        BrushDefinition(name: "Soft Kneaded Eraser", notes: "Gentle alpha eraser for lifting shading.", category: .erasers, spacing: 0.06, shapeKind: .round, hardness: 0.25, flow: 0.65, pressureSizeResponse: 0.6, pressureOpacityResponse: 0.7, defaultSizePx: 50),
        BrushDefinition(name: "Hard Precision Eraser", notes: "Clean hard-edged eraser for line art.", category: .erasers, spacing: 0.04, streamline: 0.30, shapeKind: .round, hardness: 0.96, flow: 1.0, pressureSizeResponse: 0.5, pressureOpacityResponse: 0.1, defaultSizePx: 28),
        BrushDefinition(name: "Hard Pixel Brush", notes: "Crisp pixel grid brush for sprites.", category: .pixelArt, spacing: 0.12, streamline: 0.0, shapeKind: .round, hardness: 1.0, flow: 1.0, pressureSizeResponse: 0.0, pressureOpacityResponse: 0.0, minSizePx: 1.0, defaultSizePx: 4.0),
        BrushDefinition(name: "Luminous Spark Dust", notes: "Scattered glow particles with colour jitter.", category: .specialFX, spacing: 0.35, jitter: 0.70, shapeKind: .round, hardness: 0.15, shapeScatter: 0.8, shapeCount: 4, flow: 0.65, hueJitter: 0.15, saturationJitter: 0.2, defaultSizePx: 32),
        BrushDefinition(name: "Atmospheric Cloud", notes: "Large soft background wash.", category: .backgrounds, spacing: 0.12, jitter: 0.20, shapeKind: .textured, hardness: 0.10, grainScale: 2.8, grainDepth: 0.55, flow: 0.28, defaultSizePx: 180)
    ]
}
