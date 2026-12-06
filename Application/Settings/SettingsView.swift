import SwiftUI

public struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject public var preferences: StudioPreferences

    public init(preferences: StudioPreferences) {
        self.preferences = preferences
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Apple Pencil") {
                    Toggle("Pencil-Only Drawing (Palm & Finger Rejection)", isOn: $preferences.settings.pencilOnlyDrawing)
                    Toggle("Palm Rejection", isOn: $preferences.settings.palmRejectionEnabled)

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Pressure Curve Gamma")
                            Spacer()
                            Text(String(format: "%.2f", preferences.settings.pressureSensitivityCurveGamma))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(StudioTheme.textSecondary)
                        }
                        Slider(value: $preferences.settings.pressureSensitivityCurveGamma, in: 0.4...2.2, step: 0.05)
                    }

                    Picker("Double-Tap Action", selection: $preferences.settings.doubleTapPreference) {
                        ForEach(PencilDoubleTapPreference.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                }

                Section("Touch Gestures") {
                    Picker("Two-Finger Tap", selection: $preferences.settings.twoFingerTapAction) {
                        ForEach(TwoFingerTapAction.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                    Picker("Three-Finger Tap", selection: $preferences.settings.threeFingerTapAction) {
                        ForEach(ThreeFingerTapAction.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                }

                Section("Canvas & Autosave") {
                    Picker("Default Colour Profile", selection: $preferences.settings.defaultColorProfile) {
                        ForEach(ColorProfile.allCases) { profile in
                            Text(profile.rawValue).tag(profile)
                        }
                    }
                    Toggle("Show Dynamic Brush Cursor", isOn: $preferences.settings.showBrushCursor)
                    Toggle("Time-Lapse Recording Default", isOn: $preferences.settings.timelapseDefaultEnabled)
                    Stepper(
                        "Autosave Interval: \(Int(preferences.settings.autosaveIntervalSeconds))s",
                        value: $preferences.settings.autosaveIntervalSeconds,
                        in: 5...120,
                        step: 5
                    )
                }

                Section("Interface & Accessibility") {
                    Toggle("Light Studio Interface", isOn: $preferences.settings.useLightAppearance)
                    Toggle("High-Contrast Controls", isOn: $preferences.settings.highContrastControls)
                    Toggle("Haptic Feedback", isOn: $preferences.settings.hapticFeedbackEnabled)
                }

                Section {
                    Button("Reset All Preferences to Defaults", role: .destructive) {
                        preferences.resetToDefaults()
                    }
                }
            }
            .navigationTitle("Studio Preferences")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(preferences.settings.useLightAppearance ? .light : .dark)
    }
}
