import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct ReferenceCompanionView: View {
    @Binding public var isPresented: Bool
    @ObservedObject public var colourModel: ColourStudioModel

    @State private var referenceImages: [UIImage] = []
    @State private var activeIndex: Int = 0
    @State private var windowOffset: CGSize = CGSize(width: 24, height: 90)
    @State private var dragStartOffset: CGSize = .zero
    @State private var windowSize: CGSize = CGSize(width: 280, height: 320)
    @State private var imageScale: CGFloat = 1.0
    @State private var imagePan: CGSize = .zero
    @State private var showImporter = false
    @State private var isEyedropperActive = false

    public init(isPresented: Binding<Bool>, colourModel: ColourStudioModel) {
        _isPresented = isPresented
        self.colourModel = colourModel
    }

    private var currentImage: UIImage? {
        guard referenceImages.indices.contains(activeIndex) else { return nil }
        return referenceImages[activeIndex]
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Draggable Title Bar
            HStack(spacing: 8) {
                Text("Reference")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(StudioTheme.textPrimary)
                Spacer()
                Button {
                    isEyedropperActive.toggle()
                } label: {
                    Image(systemName: "eyedropper")
                        .font(.caption)
                        .foregroundStyle(isEyedropperActive ? StudioTheme.accentBlue : StudioTheme.textSecondary)
                }
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.textSecondary)
                }
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.textMuted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(StudioTheme.panelElevated)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        windowOffset = CGSize(
                            width: dragStartOffset.width + value.translation.width,
                            height: dragStartOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        dragStartOffset = windowOffset
                    }
            )

            // Reference Canvas Area
            GeometryReader { geo in
                ZStack {
                    StudioTheme.canvasBackdrop
                    if let uiImage = currentImage {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(imageScale)
                            .offset(imagePan)
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        if isEyedropperActive {
                                            pickColor(from: uiImage, at: val.location, in: geo.size)
                                        } else {
                                            imagePan = val.translation
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { scale in
                                        imageScale = max(0.5, min(6.0, scale))
                                    }
                            )
                    } else {
                        Button("Import Reference Image") {
                            showImporter = true
                        }
                        .font(.caption)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .clipped()
            }

            // Bottom Resize + Tabs
            HStack {
                if referenceImages.count > 1 {
                    ForEach(referenceImages.indices, id: \.self) { idx in
                        Button("\(idx + 1)") { activeIndex = idx }
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .background(activeIndex == idx ? StudioTheme.accentBlue : StudioTheme.panelSecondary)
                            .clipShape(Capsule())
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption2)
                    .foregroundStyle(StudioTheme.textMuted)
                    .padding(6)
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                windowSize.width = max(200, min(560, windowSize.width + v.translation.width * 0.2))
                                windowSize.height = max(200, min(620, windowSize.height + v.translation.height * 0.2))
                            }
                    )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(StudioTheme.panelPrimary)
        }
        .frame(width: windowSize.width, height: windowSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(StudioTheme.borderActive))
        .shadow(color: .black.opacity(0.45), radius: 12)
        .offset(windowOffset)
        .onAppear { dragStartOffset = windowOffset }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                for url in urls {
                    let accessed = url.startAccessingSecurityScopedResource()
                    if let data = try? Data(contentsOf: url), let img = UIImage(data: data) {
                        referenceImages.append(img)
                        activeIndex = referenceImages.count - 1
                    }
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
            }
        }
    }

    private func pickColor(from image: UIImage, at location: CGPoint, in containerSize: CGSize) {
        guard let cg = image.cgImage else { return }
        let nx = max(0, min(1, location.x / max(1, containerSize.width)))
        let ny = max(0, min(1, location.y / max(1, containerSize.height)))
        let px = Int(nx * CGFloat(cg.width - 1))
        let py = Int(ny * CGFloat(cg.height - 1))

        guard let data = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return }
        let bpp = max(4, cg.bitsPerPixel / 8)
        let offset = py * cg.bytesPerRow + px * bpp
        guard offset + 2 < CFDataGetLength(data) else { return }
        let r = Float(ptr[offset]) / 255.0
        let g = Float(ptr[offset + 1]) / 255.0
        let b = Float(ptr[offset + 2]) / 255.0
        colourModel.primaryColor = StudioColor(red: r, green: g, blue: b)
    }
}
