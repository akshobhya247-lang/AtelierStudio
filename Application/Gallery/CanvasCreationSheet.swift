import SwiftUI
import UIKit

public struct CanvasCreationSheet: View {
    @Environment(\.dismiss) private var dismiss

    public let capabilityBudget: DeviceCapabilityBudget
    public let customPresets: [CanvasPreset]
    public let defaultColorProfile: ColorProfile
    public let onCreate: (String, CanvasSpecification) -> Void
    public let onSavePreset: (String, CanvasSpecification) -> Void

    @State private var title: String = "Untitled Artwork"
    @State private var selectedUnit: PhysicalUnit = .pixels
    @State private var widthInput: Double = 3000
    @State private var heightInput: Double = 4000
    @State private var dpi: Int = 300
    @State private var colorProfile: ColorProfile
    @State private var bitDepth: CanvasBitDepth = .eightBit
    @State private var isTransparentBackground: Bool = false
    @State private var backgroundColor: Color = Color(red: 0.98, green: 0.98, blue: 0.98)
    @State private var selectedCategory: CanvasPreset.Category = .illustration
    @State private var presetNameToSave: String = ""
    @State private var showingSavePresetAlert: Bool = false

    public init(
        capabilityBudget: DeviceCapabilityBudget,
        customPresets: [CanvasPreset],
        defaultColorProfile: ColorProfile,
        onCreate: @escaping (String, CanvasSpecification) -> Void,
        onSavePreset: @escaping (String, CanvasSpecification) -> Void
    ) {
        self.capabilityBudget = capabilityBudget
        self.customPresets = customPresets
        self.defaultColorProfile = defaultColorProfile
        self.onCreate = onCreate
        self.onSavePreset = onSavePreset
        _colorProfile = State(initialValue: defaultColorProfile)
    }

    private var pixelWidth: Int {
        max(16, min(capabilityBudget.maxTextureDimension, selectedUnit.toPixels(value: widthInput, dpi: dpi)))
    }

    private var pixelHeight: Int {
        max(16, min(capabilityBudget.maxTextureDimension, selectedUnit.toPixels(value: heightInput, dpi: dpi)))
    }

    private var maxLayers: Int {
        capabilityBudget.maximumLayers(width: pixelWidth, height: pixelHeight, bitDepth: bitDepth)
    }

    private var estimatedMemoryMB: Double {
        capabilityBudget.estimatedDocumentMemoryMB(width: pixelWidth, height: pixelHeight, bitDepth: bitDepth)
    }

    private var currentSpec: CanvasSpecification {
        let resolved = UIColor(backgroundColor)
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return CanvasSpecification(
            widthPx: pixelWidth,
            heightPx: pixelHeight,
            dpi: dpi,
            colorProfile: colorProfile,
            bitDepth: bitDepth,
            backgroundColor: StudioColor(red: Float(r), green: Float(g), blue: Float(b), alpha: 1.0),
            isTransparentBackground: isTransparentBackground
        )
    }

    private var filteredPresets: [CanvasPreset] {
        (CanvasPreset.builtInPresets + customPresets).filter { $0.category == selectedCategory }
    }

    public var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                // Left Pane: Presets
                VStack(alignment: .leading, spacing: 14) {
                    Text("Presets")
                        .font(.headline)
                        .foregroundStyle(StudioTheme.textPrimary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CanvasPreset.Category.allCases, id: \.self) { category in
                                Button(category.rawValue) {
                                    selectedCategory = category
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selectedCategory == category ? StudioTheme.accentBlue : StudioTheme.panelSecondary)
                                .foregroundStyle(StudioTheme.textPrimary)
                                .clipShape(Capsule())
                            }
                        }
                    }

                    List(filteredPresets) { preset in
                        Button {
                            applyPreset(preset)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(StudioTheme.textPrimary)
                                    Text("\(preset.spec.widthPx) × \(preset.spec.heightPx) px • \(preset.spec.dpi) DPI • \(preset.spec.colorProfile.shortName)")
                                        .font(.caption)
                                        .foregroundStyle(StudioTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.right.circle")
                                    .foregroundStyle(StudioTheme.accentBlue)
                            }
                        }
                        .listRowBackground(StudioTheme.panelSecondary)
                    }
                    .scrollContentBackground(.hidden)
                }
                .padding()
                .frame(width: 330)
                .background(StudioTheme.panelPrimary)

                Divider().overlay(StudioTheme.borderSubtle)

                // Right Pane: Custom Canvas Dimensions & Colour Profile
                Form {
                    Section("Artwork Details") {
                        TextField("Artwork Name", text: $title)
                        Picker("Units", selection: $selectedUnit) {
                            ForEach(PhysicalUnit.allCases) { unit in
                                Text(unit.rawValue.uppercased()).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedUnit) { oldUnit, newUnit in
                            let pxW = oldUnit.toPixels(value: widthInput, dpi: dpi)
                            let pxH = oldUnit.toPixels(value: heightInput, dpi: dpi)
                            widthInput = newUnit.fromPixels(pxW, dpi: dpi)
                            heightInput = newUnit.fromPixels(pxH, dpi: dpi)
                        }

                        HStack {
                            VStack(alignment: .leading) {
                                Text("Width (\(selectedUnit.rawValue))")
                                    .font(.caption)
                                    .foregroundStyle(StudioTheme.textSecondary)
                                TextField("Width", value: $widthInput, format: .number)
                                    .keyboardType(.decimalPad)
                            }

                            Button {
                                let w = widthInput
                                widthInput = heightInput
                                heightInput = w
                            } label: {
                                Image(systemName: "arrow.left.arrow.right.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(StudioTheme.accentBlue)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Swap Orientation")

                            VStack(alignment: .leading) {
                                Text("Height (\(selectedUnit.rawValue))")
                                    .font(.caption)
                                    .foregroundStyle(StudioTheme.textSecondary)
                                TextField("Height", value: $heightInput, format: .number)
                                    .keyboardType(.decimalPad)
                            }
                        }

                        Stepper("DPI: \(dpi)", value: $dpi, in: 72...1200, step: 10)
                    }

                    Section("Colour & Bit Depth") {
                        Picker("Colour Profile", selection: $colorProfile) {
                            ForEach(ColorProfile.allCases) { profile in
                                Text(profile.rawValue).tag(profile)
                            }
                        }
                        Picker("Bit Depth", selection: $bitDepth) {
                            ForEach(CanvasBitDepth.allCases) { depth in
                                Text(depth.label).tag(depth)
                            }
                        }
                        Toggle("Transparent Background", isOn: $isTransparentBackground)
                        if !isTransparentBackground {
                            ColorPicker("Background Colour", selection: $backgroundColor, supportsOpacity: false)
                        }
                    }

                    Section("Device Memory & Layer Budget") {
                        LabeledContent("Pixel Dimensions", value: "\(pixelWidth) × \(pixelHeight) px")
                        LabeledContent("Maximum Supported Layers", value: "\(maxLayers)")
                        LabeledContent("Estimated Working Memory", value: String(format: "%.1f MB", estimatedMemoryMB))
                        LabeledContent("GPU Max Texture Size", value: "\(capabilityBudget.maxTextureDimension) px")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(StudioTheme.canvasBackdrop)
            }
            .navigationTitle("New Canvas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save Preset") {
                        showingSavePresetAlert = true
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(title, currentSpec)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .alert("Save Custom Preset", isPresented: $showingSavePresetAlert) {
                TextField("Preset Name", text: $presetNameToSave)
                Button("Save") {
                    let clean = presetNameToSave.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        onSavePreset(clean, currentSpec)
                        selectedCategory = .custom
                    }
                    presetNameToSave = ""
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    private func applyPreset(_ preset: CanvasPreset) {
        dpi = preset.spec.dpi
        colorProfile = preset.spec.colorProfile
        bitDepth = preset.spec.bitDepth
        isTransparentBackground = preset.spec.isTransparentBackground
        widthInput = selectedUnit.fromPixels(preset.spec.widthPx, dpi: dpi)
        heightInput = selectedUnit.fromPixels(preset.spec.heightPx, dpi: dpi)
    }
}
