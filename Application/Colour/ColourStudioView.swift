import SwiftUI

public struct ColourStudioView: View {
    @ObservedObject public var model: ColourStudioModel
    @State private var selectedTab: ColourTab = .classic
    @State private var hexInput: String = ""

    public enum ColourTab: String, CaseIterable, Identifiable {
        case classic = "Classic"
        case harmony = "Harmony"
        case values = "Values"
        case palettes = "Palettes"
        public var id: String { rawValue }
    }

    public init(model: ColourStudioModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Colour Studio")
                    .font(.headline)
                    .foregroundStyle(StudioTheme.textPrimary)
                Spacer()
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: Double(model.primaryColor.red), green: Double(model.primaryColor.green), blue: Double(model.primaryColor.blue)))
                        .frame(width: 28, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.4)))
                    Button {
                        model.swapPrimarySecondary()
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.caption)
                    }
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: Double(model.secondaryColor.red), green: Double(model.secondaryColor.green), blue: Double(model.secondaryColor.blue)))
                        .frame(width: 22, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.25)))
                }
            }

            Picker("Mode", selection: $selectedTab) {
                ForEach(ColourTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch selectedTab {
            case .classic:
                classicPickerView
            case .harmony:
                harmonyView
            case .values:
                valuesView
            case .palettes:
                palettesView
            }

            if !model.recentColors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(StudioTheme.textSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(model.recentColors.enumerated()), id: \.offset) { _, c in
                                swatchButton(c, size: 24)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(StudioTheme.panelPrimary)
        .onAppear { hexInput = model.hexString }
        .onChange(of: model.primaryColor) { _, _ in
            hexInput = model.hexString
        }
    }

    private var classicPickerView: some View {
        VStack(spacing: 12) {
            // Saturation / Brightness interactive pad
            GeometryReader { geo in
                ZStack {
                    Color(hue: Double(model.hue), saturation: 1, brightness: 1)
                    LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)

                    Circle()
                        .stroke(.white, lineWidth: 2)
                        .frame(width: 18, height: 18)
                        .shadow(radius: 2)
                        .position(
                            x: CGFloat(model.saturation) * geo.size.width,
                            y: CGFloat(1 - model.brightness) * geo.size.height
                        )
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let sat = Float(max(0, min(1, value.location.x / max(1, geo.size.width))))
                            let bri = Float(max(0, min(1, 1 - value.location.y / max(1, geo.size.height))))
                            model.updateFromHSB(saturation: sat, brightness: bri)
                        }
                )
            }
            .frame(height: 170)

            sliderRow(title: "Hue", value: Binding(
                get: { Double(model.hue) },
                set: { model.updateFromHSB(hue: Float($0)) }
            ))
            sliderRow(title: "Sat", value: Binding(
                get: { Double(model.saturation) },
                set: { model.updateFromHSB(saturation: Float($0)) }
            ))
            sliderRow(title: "Bri", value: Binding(
                get: { Double(model.brightness) },
                set: { model.updateFromHSB(brightness: Float($0)) }
            ))
        }
    }

    private var harmonyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Harmony", selection: $model.harmonyMode) {
                ForEach(ColourHarmonyMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)

            HStack(spacing: 10) {
                swatchButton(model.primaryColor, size: 42)
                ForEach(Array(model.harmonyColors().enumerated()), id: \.offset) { _, color in
                    swatchButton(color, size: 42)
                }
            }

            sliderRow(title: "Hue", value: Binding(
                get: { Double(model.hue) },
                set: { model.updateFromHSB(hue: Float($0)) }
            ))
        }
    }

    private var valuesView: some View {
        VStack(spacing: 10) {
            sliderRow(title: "R", value: Binding(
                get: { Double(model.primaryColor.red) },
                set: { model.primaryColor = StudioColor(red: Float($0), green: model.primaryColor.green, blue: model.primaryColor.blue) }
            ))
            sliderRow(title: "G", value: Binding(
                get: { Double(model.primaryColor.green) },
                set: { model.primaryColor = StudioColor(red: model.primaryColor.red, green: Float($0), blue: model.primaryColor.blue) }
            ))
            sliderRow(title: "B", value: Binding(
                get: { Double(model.primaryColor.blue) },
                set: { model.primaryColor = StudioColor(red: model.primaryColor.red, green: model.primaryColor.green, blue: Float($0)) }
            ))

            HStack {
                Text("HEX")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(StudioTheme.textSecondary)
                TextField("#RRGGBB", text: $hexInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        model.applyHex(hexInput)
                    }
                Button("Apply") {
                    model.applyHex(hexInput)
                }
                .font(.caption.weight(.semibold))
            }
        }
    }

    private var palettesView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Palettes")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(StudioTheme.textPrimary)
                Spacer()
                Button("+ Add Current") {
                    model.addSwatchToFirstPalette(model.primaryColor)
                }
                .font(.caption)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.palettes) { palette in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(palette.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(StudioTheme.textSecondary)
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 6), count: 7), spacing: 6) {
                                ForEach(Array(palette.swatches.enumerated()), id: \.offset) { _, swatch in
                                    swatchButton(swatch, size: 30)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 210)
        }
    }

    private func swatchButton(_ color: StudioColor, size: CGFloat) -> some View {
        Button {
            model.primaryColor = color
        } label: {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(red: Double(color.red), green: Double(color.green), blue: Double(color.blue)))
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioTheme.borderActive, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func sliderRow(title: String, value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption.monospaced())
                .foregroundStyle(StudioTheme.textSecondary)
                .frame(width: 28, alignment: .leading)
            Slider(value: value, in: 0...1)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(StudioTheme.textSecondary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}
