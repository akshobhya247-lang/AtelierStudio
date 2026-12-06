import SwiftUI
import UIKit

/// Complete 12-category Brush Studio with live interactive StrokeInterpolator preview pad.
public struct BrushStudioView: View {
    public enum StudioSection: String, CaseIterable, Identifiable {
        case strokePath = "Stroke Path"
        case stabilisation = "Stabilisation"
        case taper = "Taper"
        case shape = "Shape"
        case grain = "Grain"
        case rendering = "Rendering"
        case wetMix = "Wet Mix"
        case colourDynamics = "Colour Dynamics"
        case dynamics = "Dynamics"
        case applePencil = "Apple Pencil"
        case properties = "Properties"
        case about = "About This Brush"

        public var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var draft: BrushDefinition
    @State private var activeSection: StudioSection = .strokePath
    @State private var previewPoints: [CGPoint] = []
    @State private var exportShareURL: URL?

    public let onSave: (BrushDefinition) -> Void
    public let onDuplicate: () -> Void
    public let onReset: () -> Void

    public init(
        brush: BrushDefinition,
        onSave: @escaping (BrushDefinition) -> Void,
        onDuplicate: @escaping () -> Void,
        onReset: @escaping () -> Void
    ) {
        _draft = State(initialValue: brush)
        self.onSave = onSave
        self.onDuplicate = onDuplicate
        self.onReset = onReset
    }

    public var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                // Left: 12 Studio Categories
                List(StudioSection.allCases, selection: Binding(
                    get: { activeSection },
                    set: { if let v = $0 { activeSection = v } }
                )) { section in
                    HStack {
                        Text(section.rawValue)
                            .font(.subheadline)
                            .foregroundStyle(activeSection == section ? .white : StudioTheme.textSecondary)
                        Spacer()
                    }
                    .listRowBackground(activeSection == section ? StudioTheme.accentBlue : StudioTheme.panelPrimary)
                    .contentShape(Rectangle())
                    .onTapGesture { activeSection = section }
                }
                .listStyle(.plain)
                .frame(width: 210)
                .background(StudioTheme.panelPrimary)

                Divider().overlay(StudioTheme.borderSubtle)

                // Middle: Settings Form for Selected Category
                Form {
                    sectionControls
                }
                .scrollContentBackground(.hidden)
                .background(StudioTheme.canvasBackdrop)
                .frame(width: 360)

                Divider().overlay(StudioTheme.borderSubtle)

                // Right: Real-Time Drawing Preview Pad
                VStack(spacing: 12) {
                    HStack {
                        Text("Drawing Pad")
                            .font(.headline)
                            .foregroundStyle(StudioTheme.textPrimary)
                        Spacer()
                        Button("Clear Pad") { previewPoints.removeAll() }
                            .font(.caption)
                    }

                    BrushLivePreviewPad(brush: draft, userPoints: $previewPoints)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(red: 0.96, green: 0.96, blue: 0.97))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(StudioTheme.borderActive))

                    Text("Draw directly on the pad to test live spacing, StreamLine, grain & taper.")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.textSecondary)
                }
                .padding(16)
                .background(StudioTheme.panelPrimary)
            }
            .navigationTitle("Brush Studio — \(draft.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Reset") { onReset(); dismiss() }
                    Button("Duplicate") { onDuplicate(); dismiss() }
                    Button("Export") { exportBrush() }
                    Button("Done") { onSave(draft); dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .sheet(isPresented: Binding(
                get: { exportShareURL != nil },
                set: { if !$0 { exportShareURL = nil } }
            )) {
                if let url = exportShareURL {
                    BrushActivitySheet(items: [url])
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var sectionControls: some View {
        switch activeSection {
        case .strokePath:
            Section("Stroke Path") {
                slider("Spacing", $draft.spacing, 0.02...1.0)
                slider("Jitter", $draft.jitter, 0...1.0)
                slider("Fall Off", $draft.fallOff, 0...1.0)
            }
        case .stabilisation:
            Section("Stabilisation") {
                slider("StreamLine", $draft.streamline, 0...1.0)
                slider("Stabilisation", $draft.stabilisation, 0...1.0)
                slider("Motion Filtering", $draft.motionFiltering, 0...1.0)
            }
        case .taper:
            Section("Taper") {
                slider("Start Taper", $draft.startTaper, 0...1.0)
                slider("End Taper", $draft.endTaper, 0...1.0)
                slider("Size Taper", $draft.taperSize, 0...1.0)
                slider("Opacity Taper", $draft.taperOpacity, 0...1.0)
            }
        case .shape:
            Section("Shape") {
                Picker("Shape Source", selection: $draft.shapeKind) {
                    Text("Round").tag(BrushShapeKind.round)
                    Text("Textured").tag(BrushShapeKind.textured)
                    Text("Chisel / Flat").tag(BrushShapeKind.chisel)
                }
                slider("Hardness", $draft.hardness, 0...1.0)
                slider("Scatter", $draft.shapeScatter, 0...1.0)
                Stepper("Stamp Count: \(draft.shapeCount)", value: $draft.shapeCount, in: 1...8)
                Toggle("Follow Stroke Direction", isOn: $draft.shapeRotationFollowsStroke)
            }
        case .grain:
            Section("Grain") {
                slider("Grain Scale", $draft.grainScale, 0.25...4.0)
                slider("Grain Depth", $draft.grainDepth, 0...1.0)
                slider("Grain Contrast", $draft.grainContrast, 0...1.0)
            }
        case .rendering:
            Section("Rendering") {
                slider("Flow", $draft.flow, 0.01...1.0)
                slider("Default Opacity", $draft.defaultOpacity, 0.05...1.0)
            }
        case .wetMix:
            Section("Wet Mix") {
                slider("Dilution", $draft.wetMixDilution, 0...1.0)
                slider("Charge", $draft.wetMixCharge, 0...1.0)
                slider("Pull", $draft.wetMixPull, 0...1.0)
            }
        case .colourDynamics:
            Section("Colour Dynamics") {
                slider("Hue Jitter", $draft.hueJitter, 0...1.0)
                slider("Saturation Jitter", $draft.saturationJitter, 0...1.0)
                slider("Brightness Jitter", $draft.brightnessJitter, 0...1.0)
            }
        case .dynamics:
            Section("Dynamics") {
                slider("Pressure Size", $draft.pressureSizeResponse, 0...1.0)
                slider("Pressure Opacity", $draft.pressureOpacityResponse, 0...1.0)
                slider("Pressure Flow", $draft.pressureFlowResponse, 0...1.0)
            }
        case .applePencil:
            Section("Apple Pencil") {
                slider("Tilt Size Response", $draft.tiltSizeResponse, 0...1.0)
                Toggle("Azimuth / Tilt Rotation", isOn: $draft.tiltAngleAffectsRotation)
                Toggle("Apple Pencil Pro Barrel Roll", isOn: $draft.barrelRollEnabled)
            }
        case .properties:
            Section("Size & Opacity Limits") {
                slider("Default Size (px)", $draft.defaultSizePx, 1...300)
                slider("Minimum Size (px)", $draft.minSizePx, 1...100)
                slider("Maximum Size (px)", $draft.maxSizePx, 20...600)
                slider("Min Opacity", $draft.minOpacity, 0...1.0)
                slider("Max Opacity", $draft.maxOpacity, 0.1...1.0)
            }
        case .about:
            Section("About This Brush") {
                TextField("Name", text: $draft.name)
                TextField("Author", text: $draft.author)
                TextField("Description", text: $draft.notes)
                Picker("Category", selection: $draft.category) {
                    ForEach(BrushCategory.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        HStack {
            Text(title)
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Float($0) }),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption.monospacedDigit())
                .foregroundStyle(StudioTheme.textSecondary)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func exportBrush() {
        guard let data = try? BrushImportExportService.exportNativeBrush(draft) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(draft.name).atelierbrush")
        try? data.write(to: url, options: [.atomic])
        exportShareURL = url
    }
}

private struct BrushLivePreviewPad: View {
    let brush: BrushDefinition
    @Binding var userPoints: [CGPoint]

    var body: some View {
        Canvas { context, size in
            let points: [CGPoint]
            if userPoints.count >= 2 {
                points = userPoints
            } else {
                // Default S-curve sample stroke driven by real StrokeInterpolator
                let w = size.width
                let h = size.height
                points = stride(from: 0.08, through: 0.92, by: 0.02).map { t in
                    CGPoint(
                        x: w * t,
                        y: h * 0.5 + sin(t * .pi * 2.5) * (h * 0.24)
                    )
                }
            }

            let interpolator = StrokeInterpolator()
            var dabs: [BrushDab] = []
            for (i, pt) in points.enumerated() {
                let progress = Float(i) / Float(max(1, points.count - 1))
                let simPressure = sin(progress * .pi) * 0.85 + 0.15
                let sample = StrokeInputSample(
                    position: SIMD2<Float>(Float(pt.x), Float(pt.y)),
                    pressure: simPressure
                )
                if i == 0 {
                    dabs.append(contentsOf: interpolator.beginStroke(
                        at: sample,
                        brush: brush,
                        color: StudioColor(red: 0.10, green: 0.12, blue: 0.16),
                        sizePx: min(46, brush.defaultSizePx),
                        opacity: brush.defaultOpacity
                    ))
                } else {
                    dabs.append(contentsOf: interpolator.appendSample(
                        sample,
                        brush: brush,
                        color: StudioColor(red: 0.10, green: 0.12, blue: 0.16),
                        sizePx: min(46, brush.defaultSizePx),
                        opacity: brush.defaultOpacity
                    ))
                }
            }

            for dab in dabs {
                let r = CGFloat(dab.radiusPx)
                let hScale: CGFloat = (dab.shapeKind == .chisel) ? 0.42 : 1.0
                let rect = CGRect(x: CGFloat(dab.center.x) - r, y: CGFloat(dab.center.y) - r * hScale, width: r * 2, height: r * 2 * hScale)
                let alpha = Double(dab.color.alpha * dab.flow) * (1.0 - Double(brush.grainDepth) * 0.35)
                let fill = Color(
                    red: Double(dab.color.red),
                    green: Double(dab.color.green),
                    blue: Double(dab.color.blue),
                    opacity: max(0.02, min(1.0, alpha))
                )
                context.fill(Path(ellipseIn: rect), with: .color(fill))
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    userPoints.append(value.location)
                }
        )
    }
}

private struct BrushActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
