import Foundation
import Combine

public enum ColourHarmonyMode: String, CaseIterable, Identifiable, Sendable {
    case complementary = "Complementary"
    case splitComplementary = "Split Complementary"
    case analogous = "Analogous"
    case triadic = "Triadic"
    case tetradic = "Tetradic"

    public var id: String { rawValue }
}

public struct ColourPalette: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var swatches: [StudioColor]

    public init(id: UUID = UUID(), name: String, swatches: [StudioColor]) {
        self.id = id
        self.name = name
        self.swatches = swatches
    }

    public static let defaultPalettes: [ColourPalette] = [
        ColourPalette(
            name: "Studio Essentials",
            swatches: [
                .black,
                .white,
                StudioColor(red: 0.88, green: 0.24, blue: 0.22),
                StudioColor(red: 0.95, green: 0.58, blue: 0.14),
                StudioColor(red: 0.96, green: 0.84, blue: 0.22),
                StudioColor(red: 0.22, green: 0.72, blue: 0.42),
                StudioColor(red: 0.20, green: 0.52, blue: 0.92),
                StudioColor(red: 0.58, green: 0.32, blue: 0.88)
            ]
        ),
        ColourPalette(
            name: "Skin & Portrait",
            swatches: [
                StudioColor(red: 0.97, green: 0.86, blue: 0.78),
                StudioColor(red: 0.91, green: 0.73, blue: 0.61),
                StudioColor(red: 0.79, green: 0.56, blue: 0.43),
                StudioColor(red: 0.58, green: 0.37, blue: 0.27),
                StudioColor(red: 0.34, green: 0.20, blue: 0.15)
            ]
        )
    ]
}

@MainActor
public final class ColourStudioModel: ObservableObject {
    @Published public var primaryColor: StudioColor {
        didSet {
            let hsb = primaryColor.hsbComponents
            if abs(hsb.hue - hue) > 0.002 || abs(hsb.saturation - saturation) > 0.002 || abs(hsb.brightness - brightness) > 0.002 {
                hue = hsb.hue
                saturation = hsb.saturation
                brightness = hsb.brightness
            }
        }
    }
    @Published public var secondaryColor: StudioColor = .white
    @Published public var recentColors: [StudioColor] = []
    @Published public var palettes: [ColourPalette] = ColourPalette.defaultPalettes
    @Published public var harmonyMode: ColourHarmonyMode = .complementary

    @Published public var hue: Float = 0.60
    @Published public var saturation: Float = 0.78
    @Published public var brightness: Float = 0.85

    public init(initialColor: StudioColor = StudioColor(red: 0.12, green: 0.14, blue: 0.18)) {
        self.primaryColor = initialColor
        let hsb = initialColor.hsbComponents
        self.hue = hsb.hue
        self.saturation = hsb.saturation
        self.brightness = hsb.brightness
    }

    public func updateFromHSB(hue: Float? = nil, saturation: Float? = nil, brightness: Float? = nil) {
        if let hue { self.hue = max(0, min(1, hue)) }
        if let saturation { self.saturation = max(0, min(1, saturation)) }
        if let brightness { self.brightness = max(0, min(1, brightness)) }
        primaryColor = StudioColor(hue: self.hue, saturation: self.saturation, brightness: self.brightness, alpha: 1.0)
    }

    public func swapPrimarySecondary() {
        let old = primaryColor
        primaryColor = secondaryColor
        secondaryColor = old
    }

    public func recordUsedColor(_ color: StudioColor) {
        if recentColors.first == color { return }
        recentColors.removeAll { $0 == color }
        recentColors.insert(color, at: 0)
        if recentColors.count > 16 {
            recentColors.removeLast()
        }
    }

    public var hexString: String {
        let r = Int((primaryColor.red * 255).rounded())
        let g = Int((primaryColor.green * 255).rounded())
        let b = Int((primaryColor.blue * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    public func applyHex(_ hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return }
        let r = Float((val >> 16) & 0xFF) / 255.0
        let g = Float((val >> 8) & 0xFF) / 255.0
        let b = Float(val & 0xFF) / 255.0
        primaryColor = StudioColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    public func harmonyColors() -> [StudioColor] {
        let offsets: [Float]
        switch harmonyMode {
        case .complementary:
            offsets = [0.5]
        case .splitComplementary:
            offsets = [Float(5.0 / 12.0), Float(7.0 / 12.0)]
        case .analogous:
            offsets = [Float(-1.0 / 12.0), Float(1.0 / 12.0)]
        case .triadic:
            offsets = [Float(1.0 / 3.0), Float(2.0 / 3.0)]
        case .tetradic:
            offsets = [0.25, 0.5, 0.75]
        }
        return offsets.map { delta in
            StudioColor(hue: hue + delta, saturation: saturation, brightness: brightness, alpha: 1.0)
        }
    }

    public func addSwatchToFirstPalette(_ color: StudioColor) {
        guard !palettes.isEmpty else { return }
        palettes[0].swatches.append(color)
    }
}
