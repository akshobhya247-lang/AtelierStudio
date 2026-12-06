import Foundation
import CoreGraphics
import simd
#if canImport(Metal)
import Metal
#endif

// MARK: - Colour & Pixel Formats

public enum ColorProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case sRGB = "sRGB IEC61966-2.1"
    case displayP3 = "Display P3"
    case cmykSoftProof = "Generic CMYK Soft-Proof"

    public var id: String { rawValue }

    public var shortName: String {
        switch self {
        case .sRGB: return "sRGB"
        case .displayP3: return "Display P3"
        case .cmykSoftProof: return "CMYK Proof"
        }
    }

    public var cgColorSpace: CGColorSpace {
        switch self {
        case .sRGB:
            return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        case .displayP3:
            return CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        case .cmykSoftProof:
            // Internal working space remains Display P3 linear; CMYK LUT applies at soft-proof/export.
            return CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        }
    }
}

public enum CanvasBitDepth: Int, Codable, CaseIterable, Identifiable, Sendable {
    case eightBit = 8
    case sixteenBit = 16

    public var id: Int { rawValue }

    public var bytesPerPixel: Int {
        switch self {
        case .eightBit: return 4   // RGBA8
        case .sixteenBit: return 8 // RGBA16Float
        }
    }

    public var label: String {
        switch self {
        case .eightBit: return "8-bit"
        case .sixteenBit: return "16-bit Float"
        }
    }
}

public struct StudioColor: Codable, Equatable, Hashable, Sendable {
    public var red: Float
    public var green: Float
    public var blue: Float
    public var alpha: Float

    public init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let black = StudioColor(red: 0, green: 0, blue: 0, alpha: 1)
    public static let white = StudioColor(red: 1, green: 1, blue: 1, alpha: 1)
    public static let clear = StudioColor(red: 0, green: 0, blue: 0, alpha: 0)
    public static let studioPaper = StudioColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1)

    public var simd4: SIMD4<Float> {
        SIMD4<Float>(red, green, blue, alpha)
    }

    public var premultipliedSIMD4: SIMD4<Float> {
        SIMD4<Float>(red * alpha, green * alpha, blue * alpha, alpha)
    }

    /// Converts HSB (all in 0...1) into RGB StudioColor.
    public init(hue: Float, saturation: Float, brightness: Float, alpha: Float = 1.0) {
        let h = (hue.truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let s = max(0, min(1, saturation))
        let v = max(0, min(1, brightness))

        if s == 0 {
            self.init(red: v, green: v, blue: v, alpha: alpha)
            return
        }

        let sector = h * 6.0
        let i = Int(floor(sector))
        let f = sector - Float(i)
        let p = v * (1.0 - s)
        let q = v * (1.0 - s * f)
        let t = v * (1.0 - s * (1.0 - f))

        switch i % 6 {
        case 0: self.init(red: v, green: t, blue: p, alpha: alpha)
        case 1: self.init(red: q, green: v, blue: p, alpha: alpha)
        case 2: self.init(red: p, green: v, blue: t, alpha: alpha)
        case 3: self.init(red: p, green: q, blue: v, alpha: alpha)
        case 4: self.init(red: t, green: p, blue: v, alpha: alpha)
        default: self.init(red: v, green: p, blue: q, alpha: alpha)
        }
    }

    public var hsbComponents: (hue: Float, saturation: Float, brightness: Float) {
        let maxC = max(red, max(green, blue))
        let minC = min(red, min(green, blue))
        let delta = maxC - minC

        let brightness = maxC
        let saturation = maxC == 0 ? 0 : delta / maxC

        var hue: Float = 0
        if delta > 0.00001 {
            if maxC == red {
                hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == green {
                hue = ((blue - red) / delta) + 2
            } else {
                hue = ((red - green) / delta) + 4
            }
            hue /= 6.0
            if hue < 0 { hue += 1.0 }
        }
        return (hue, saturation, brightness)
    }
}

// MARK: - Layer Blend Modes (18 Compositing Modes)

public enum LayerBlendMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal = "Normal"
    case multiply = "Multiply"
    case darken = "Darken"
    case colorBurn = "Color Burn"
    case linearBurn = "Linear Burn"
    case lighten = "Lighten"
    case screen = "Screen"
    case colorDodge = "Color Dodge"
    case add = "Add"
    case overlay = "Overlay"
    case softLight = "Soft Light"
    case hardLight = "Hard Light"
    case difference = "Difference"
    case exclusion = "Exclusion"
    case hue = "Hue"
    case saturation = "Saturation"
    case color = "Color"
    case luminosity = "Luminosity"

    public var id: String { rawValue }

    /// Numeric index matching Metal shader switch table in `CompositorShaders.metal`.
    public var shaderIndex: UInt32 {
        switch self {
        case .normal: return 0
        case .multiply: return 1
        case .darken: return 2
        case .colorBurn: return 3
        case .linearBurn: return 4
        case .lighten: return 5
        case .screen: return 6
        case .colorDodge: return 7
        case .add: return 8
        case .overlay: return 9
        case .softLight: return 10
        case .hardLight: return 11
        case .difference: return 12
        case .exclusion: return 13
        case .hue: return 14
        case .saturation: return 15
        case .color: return 16
        case .luminosity: return 17
        }
    }
}

// MARK: - Tile Grid Geometry

public struct TileCoordinate: Hashable, Codable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    public var storageKey: String { "tile_\(x)_\(y)" }
}

public enum TileMetrics {
    public static let tileSize: Int = 256
}

// MARK: - Device Memory & Layer Budget Calculator

public struct DeviceCapabilityBudget: Sendable {
    public let physicalMemoryBytes: UInt64
    public let maxTextureDimension: Int

    public init(
        physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory,
        maxTextureDimension: Int = Self.detectMaxTextureDimension()
    ) {
        self.physicalMemoryBytes = physicalMemoryBytes
        self.maxTextureDimension = maxTextureDimension
    }

    private static func detectMaxTextureDimension() -> Int {
        #if canImport(Metal)
        if MTLCreateSystemDefaultDevice() != nil {
            // Apple A12+ / M-series GPUs support 16384x16384 2D textures.
            return 16384
        }
        #endif
        return 8192
    }

    /// Computes conservative maximum layer count so GPU + CPU tile budgets stay under ~45% RAM.
    public func maximumLayers(width: Int, height: Int, bitDepth: CanvasBitDepth) -> Int {
        guard width > 0, height > 0 else { return 1 }
        let singleLayerBytes = UInt64(width) * UInt64(height) * UInt64(bitDepth.bytesPerPixel)
        let workingBudgetBytes = UInt64(Double(physicalMemoryBytes) * 0.45)
        // Reserve ~160 MB for OS, Metal pipeline state, brush scratch & composite buffers.
        let reservedBytes: UInt64 = 160 * 1024 * 1024
        let usable = workingBudgetBytes > reservedBytes ? (workingBudgetBytes - reservedBytes) : (64 * 1024 * 1024)
        let rawMax = Int(usable / max(singleLayerBytes, 1))
        return max(4, min(rawMax, 250))
    }

    public func estimatedDocumentMemoryMB(width: Int, height: Int, bitDepth: CanvasBitDepth, activeLayers: Int = 4) -> Double {
        let singleLayerBytes = Double(width) * Double(height) * Double(bitDepth.bytesPerPixel)
        // Composite + scratch + active layers
        let totalBytes = singleLayerBytes * Double(activeLayers + 2)
        return totalBytes / (1024.0 * 1024.0)
    }

    public func isSupportedCanvasSize(width: Int, height: Int) -> Bool {
        width >= 16 && height >= 16 && width <= maxTextureDimension && height <= maxTextureDimension
    }
}
