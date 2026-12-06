import SwiftUI
import UIKit

public struct AdjustmentsSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedKind: AdjustmentFilterKind = .hsb
    @State private var params = AdjustmentParameters()
    @State private var previewImage: UIImage?

    public let document: ArtworkDocument
    public let renderer: TiledCanvasRenderer
    public let selectionMask: SelectionMask?
    public let engine: AdjustmentsAndFiltersEngine

    public init(
        document: ArtworkDocument,
        renderer: TiledCanvasRenderer,
        selectionMask: SelectionMask?,
        engine: AdjustmentsAndFiltersEngine
    ) {
        self.document = document
        self.renderer = renderer
        self.selectionMask = selectionMask
        self.engine = engine
    }

    public var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                List(AdjustmentFilterKind.allCases) { kind in
                    Button {
                        selectedKind = kind
                        refreshPreview()
                    } label: {
                        HStack {
                            Text(kind.rawValue)
                                .foregroundStyle(selectedKind == kind ? .white : StudioTheme.textSecondary)
                            Spacer()
                        }
                    }
                    .listRowBackground(selectedKind == kind ? StudioTheme.accentBlue : StudioTheme.panelPrimary)
                }
                .listStyle(.plain)
                .frame(width: 240)
                .background(StudioTheme.panelPrimary)

                Divider().overlay(StudioTheme.borderSubtle)

                VStack(spacing: 16) {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 280)
                            .background(StudioTheme.panelSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Form {
                        Section(selectedKind.rawValue) {
                            if selectedKind == .hsb || selectedKind == .colorBalance || selectedKind == .curves || selectedKind == .levels {
                                paramSlider("Hue / Temp", $params.hueShift, -1...1)
                                paramSlider("Saturation", $params.saturation, 0...2)
                                paramSlider("Brightness", $params.brightness, -0.5...0.5)
                                paramSlider("Contrast", $params.contrast, 0.25...2.0)
                            } else {
                                paramSlider("Intensity / Radius", $params.intensity, 0...1)
                                if selectedKind == .motionBlur || selectedKind == .halftone {
                                    paramSlider("Angle", $params.angleDegrees, 0...360)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
                .padding()
                .background(StudioTheme.canvasBackdrop)
            }
            .navigationTitle("Adjustments & Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        applyToActiveLayer()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .onAppear { refreshPreview() }
        }
        .preferredColorScheme(.dark)
    }

    private func paramSlider(_ title: String, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        HStack {
            Text(title)
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Float($0) }),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .onChange(of: value.wrappedValue) { _, _ in
                refreshPreview()
            }
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption.monospacedDigit())
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func refreshPreview() {
        guard let activeID = document.layerStack.activeLayerID else { return }
        let w = document.canvasSpec.widthPx
        let h = document.canvasSpec.heightPx
        let src = renderer.exportLayerRGBA(layerID: activeID)
        let processed = engine.process(
            rgbaData: src,
            width: w,
            height: h,
            colorProfile: document.canvasSpec.colorProfile,
            kind: selectedKind,
            params: params
        )
        if let provider = CGDataProvider(data: processed as CFData),
           let cg = CGImage(
            width: w,
            height: h,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: w * 4,
            space: document.canvasSpec.colorProfile.cgColorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
           ) {
            previewImage = UIImage(cgImage: cg)
        }
    }

    private func applyToActiveLayer() {
        guard let activeID = document.layerStack.activeLayerID else { return }
        let src = renderer.exportLayerRGBA(layerID: activeID)
        let processed = engine.process(
            rgbaData: src,
            width: document.canvasSpec.widthPx,
            height: document.canvasSpec.heightPx,
            colorProfile: document.canvasSpec.colorProfile,
            kind: selectedKind,
            params: params
        )
        renderer.applyLayerRGBA(
            processed,
            to: activeID,
            actionName: selectedKind.rawValue,
            selectionMask: selectionMask
        )
    }
}
