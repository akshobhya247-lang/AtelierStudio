import Foundation
import CoreGraphics

public enum PhysicalUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case pixels = "px"
    case inches = "in"
    case centimeters = "cm"
    case millimeters = "mm"

    public var id: String { rawValue }

    public func toPixels(value: Double, dpi: Int) -> Int {
        let effectiveDPI = Double(max(72, dpi))
        switch self {
        case .pixels:
            return Int(value.rounded())
        case .inches:
            return Int((value * effectiveDPI).rounded())
        case .centimeters:
            return Int(((value / 2.54) * effectiveDPI).rounded())
        case .millimeters:
            return Int(((value / 25.4) * effectiveDPI).rounded())
        }
    }

    public func fromPixels(_ pixels: Int, dpi: Int) -> Double {
        let effectiveDPI = Double(max(72, dpi))
        switch self {
        case .pixels:
            return Double(pixels)
        case .inches:
            return Double(pixels) / effectiveDPI
        case .centimeters:
            return (Double(pixels) / effectiveDPI) * 2.54
        case .millimeters:
            return (Double(pixels) / effectiveDPI) * 25.4
        }
    }
}

public struct CanvasSpecification: Codable, Equatable, Hashable, Sendable {
    public var widthPx: Int
    public var heightPx: Int
    public var dpi: Int
    public var colorProfile: ColorProfile
    public var bitDepth: CanvasBitDepth
    public var backgroundColor: StudioColor
    public var isTransparentBackground: Bool

    public init(
        widthPx: Int,
        heightPx: Int,
        dpi: Int = 300,
        colorProfile: ColorProfile = .displayP3,
        bitDepth: CanvasBitDepth = .eightBit,
        backgroundColor: StudioColor = .studioPaper,
        isTransparentBackground: Bool = false
    ) {
        self.widthPx = widthPx
        self.heightPx = heightPx
        self.dpi = dpi
        self.colorProfile = colorProfile
        self.bitDepth = bitDepth
        self.backgroundColor = backgroundColor
        self.isTransparentBackground = isTransparentBackground
    }

    public var tileColumns: Int {
        (widthPx + TileMetrics.tileSize - 1) / TileMetrics.tileSize
    }

    public var tileRows: Int {
        (heightPx + TileMetrics.tileSize - 1) / TileMetrics.tileSize
    }

    public var aspectRatio: CGFloat {
        guard heightPx > 0 else { return 1 }
        return CGFloat(widthPx) / CGFloat(heightPx)
    }

    public var isLandscape: Bool { widthPx >= heightPx }

    public mutating func swapOrientation() {
        let oldW = widthPx
        widthPx = heightPx
        heightPx = oldW
    }

    public var formattedDimensions: String {
        "\(widthPx) × \(heightPx) px • \(dpi) DPI"
    }
}

public struct CanvasPreset: Identifiable, Codable, Equatable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable {
        case illustration = "Illustration"
        case social = "Social Media"
        case print = "Print & Comic"
        case game = "Game Art"
        case custom = "Custom"
    }

    public let id: UUID
    public var name: String
    public var category: Category
    public var spec: CanvasSpecification
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        category: Category,
        spec: CanvasSpecification,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.spec = spec
        self.isBuiltIn = isBuiltIn
    }

    public static let builtInPresets: [CanvasPreset] = [
        CanvasPreset(
            name: "Screen Size (iPad Pro)",
            category: .illustration,
            spec: CanvasSpecification(widthPx: 2732, heightPx: 2048, dpi: 264, colorProfile: .displayP3),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Digital Illustration 4K",
            category: .illustration,
            spec: CanvasSpecification(widthPx: 4096, heightPx: 3072, dpi: 300, colorProfile: .displayP3),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Portrait Poster",
            category: .illustration,
            spec: CanvasSpecification(widthPx: 2400, heightPx: 3200, dpi: 300, colorProfile: .displayP3),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Square Social Post",
            category: .social,
            spec: CanvasSpecification(widthPx: 2048, heightPx: 2048, dpi: 150, colorProfile: .sRGB),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Vertical Reel / Story",
            category: .social,
            spec: CanvasSpecification(widthPx: 1080, heightPx: 1920, dpi: 150, colorProfile: .sRGB),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Comic Page (US Standard)",
            category: .print,
            spec: CanvasSpecification(widthPx: 2063, heightPx: 3131, dpi: 300, colorProfile: .cmykSoftProof),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Manga Manuscript (B4 600DPI)",
            category: .print,
            spec: CanvasSpecification(widthPx: 4299, heightPx: 6071, dpi: 600, colorProfile: .sRGB),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "A4 High-Res Print",
            category: .print,
            spec: CanvasSpecification(widthPx: 2480, heightPx: 3508, dpi: 300, colorProfile: .cmykSoftProof),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Character Sprite Sheet",
            category: .game,
            spec: CanvasSpecification(widthPx: 1024, heightPx: 1024, dpi: 72, colorProfile: .sRGB, isTransparentBackground: true),
            isBuiltIn: true
        ),
        CanvasPreset(
            name: "Game Environment (4K 16:9)",
            category: .game,
            spec: CanvasSpecification(widthPx: 3840, heightPx: 2160, dpi: 150, colorProfile: .displayP3),
            isBuiltIn: true
        )
    ]
}
