import Foundation
import Combine

public enum TwoFingerTapAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case undo = "Undo"
    case disabled = "Disabled"
    public var id: String { rawValue }
}

public enum ThreeFingerTapAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case redo = "Redo"
    case disabled = "Disabled"
    public var id: String { rawValue }
}

public enum PencilDoubleTapPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case switchEraser = "Switch Current Tool & Eraser"
    case switchPrevious = "Switch Current & Previous Tool"
    case showColorPalette = "Show Colour Studio"
    case showQuickMenu = "Show QuickMenu"
    case off = "Off"
    public var id: String { rawValue }
}

public struct StudioSettingsPayload: Codable, Equatable, Sendable {
    public var pencilOnlyDrawing: Bool = false
    public var palmRejectionEnabled: Bool = true
    public var pressureSensitivityCurveGamma: Double = 1.0 // 0.5 = soft, 1.0 = linear, 2.0 = firm
    public var doubleTapPreference: PencilDoubleTapPreference = .switchEraser
    public var twoFingerTapAction: TwoFingerTapAction = .undo
    public var threeFingerTapAction: ThreeFingerTapAction = .redo
    public var autosaveIntervalSeconds: TimeInterval = 15.0
    public var timelapseDefaultEnabled: Bool = true
    public var showBrushCursor: Bool = true
    public var useLightAppearance: Bool = false
    public var highContrastControls: Bool = false
    public var hapticFeedbackEnabled: Bool = true
    public var defaultColorProfile: ColorProfile = .displayP3

    public init() {}
}

public final class StudioPreferences: ObservableObject {
    private static let defaultsKey = "com.atelierstudio.preferences.v1"

    @Published public var settings: StudioSettingsPayload {
        didSet { persist() }
    }

    private let userDefaults: UserDefaults

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        if let data = userDefaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(StudioSettingsPayload.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = StudioSettingsPayload()
        }
    }

    public func resetToDefaults() {
        settings = StudioSettingsPayload()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            userDefaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
