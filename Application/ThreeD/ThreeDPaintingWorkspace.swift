import SwiftUI
import UIKit
import SceneKit
import SceneKit.ModelIO
import ModelIO
import UniformTypeIdentifiers

public enum ThreeDPaintChannel: String, CaseIterable, Identifiable, Sendable {
    case baseColor = "Base Colour"
    case roughness = "Roughness"
    case metallic = "Metallic"
    public var id: String { rawValue }
}

/// Interactive 3D UV texture-painting workspace supporting OBJ/USDZ import, PBR material maps, orbit/pan/zoom & export.
public struct ThreeDPaintingWorkspace: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject public var colourModel: ColourStudioModel

    @State private var scene: SCNScene
    @State private var activeChannel: ThreeDPaintChannel = .baseColor
    @State private var brushRadiusUVPx: CGFloat = 24
    @State private var isPaintMode: Bool = true
    @State private var lightIntensity: Double = 1200
    @State private var showModelImporter = false
    @State private var exportedFileURL: URL?

    // Backing 1024x1024 UV texture images
    @State private var diffuseImage: UIImage
    @State private var roughnessImage: UIImage
    @State private var metallicImage: UIImage

    public init(colourModel: ColourStudioModel) {
        self.colourModel = colourModel
        let initialDiffuse = Self.makeSolidTexture(color: UIColor(white: 0.85, alpha: 1), size: 1024)
        let initialRough = Self.makeSolidTexture(color: UIColor(white: 0.5, alpha: 1), size: 1024)
        let initialMetal = Self.makeSolidTexture(color: UIColor(white: 0.05, alpha: 1), size: 1024)

        _diffuseImage = State(initialValue: initialDiffuse)
        _roughnessImage = State(initialValue: initialRough)
        _metallicImage = State(initialValue: initialMetal)
        _scene = State(initialValue: Self.makeDefaultScene(diffuse: initialDiffuse, roughness: initialRough, metallic: initialMetal))
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Picker("Mode", selection: $isPaintMode) {
                        Text("Paint Surface").tag(true)
                        Text("Orbit Camera").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)

                    Picker("Map", selection: $activeChannel) {
                        ForEach(ThreeDPaintChannel.allCases) { ch in
                            Text(ch.rawValue).tag(ch)
                        }
                    }
                    .pickerStyle(.menu)

                    HStack {
                        Text("Size")
                            .font(.caption)
                        Slider(value: $brushRadiusUVPx, in: 4...120)
                            .frame(width: 110)
                    }

                    HStack {
                        Text("Light")
                            .font(.caption)
                        Slider(value: $lightIntensity, in: 200...3000)
                            .frame(width: 100)
                            .onChange(of: lightIntensity) { _, newVal in
                                scene.rootNode.childNode(withName: "StudioKeyLight", recursively: true)?.light?.intensity = newVal
                            }
                    }

                    Spacer()

                    Button("Import OBJ/USDZ") { showModelImporter = true }
                    Button("Export USDZ") { exportUSDZ() }
                    Button("Export Texture") { exportTexturePNG() }
                }
                .padding(12)
                .background(StudioTheme.panelPrimary)

                SceneKitPaintableView(
                    scene: scene,
                    allowsCameraControl: !isPaintMode,
                    onPaintUV: { uv in
                        paintUV(uv)
                    }
                )
                .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("3D Texture Painting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showModelImporter,
                allowedContentTypes: [UTType.usdz, UTType.threeDContent, UTType.data],
                allowsMultipleSelection: false
            ) { result in
                if case let .success(urls) = result, let url = urls.first {
                    load3DModel(from: url)
                }
            }
            .sheet(isPresented: Binding(
                get: { exportedFileURL != nil },
                set: { if !$0 { exportedFileURL = nil } }
            )) {
                if let url = exportedFileURL {
                    ThreeDShareSheet(items: [url])
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func paintUV(_ uv: CGPoint) {
        let targetImage: UIImage
        let paintColor: UIColor

        switch activeChannel {
        case .baseColor:
            targetImage = diffuseImage
            paintColor = UIColor(
                red: CGFloat(colourModel.primaryColor.red),
                green: CGFloat(colourModel.primaryColor.green),
                blue: CGFloat(colourModel.primaryColor.blue),
                alpha: 1.0
            )
        case .roughness:
            targetImage = roughnessImage
            let gray = CGFloat(colourModel.brightness)
            paintColor = UIColor(white: gray, alpha: 1.0)
        case .metallic:
            targetImage = metallicImage
            let gray = CGFloat(colourModel.brightness)
            paintColor = UIColor(white: gray, alpha: 1.0)
        }

        let size = targetImage.size
        let renderer = UIGraphicsImageRenderer(size: size)
        let updated = renderer.image { ctx in
            targetImage.draw(at: .zero)
            ctx.cgContext.setFillColor(paintColor.cgColor)
            let cx = uv.x * size.width
            let cy = uv.y * size.height
            let r = brushRadiusUVPx
            ctx.cgContext.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }

        switch activeChannel {
        case .baseColor:
            diffuseImage = updated
            applyMaterialMap(updated, keyPath: \.diffuse)
        case .roughness:
            roughnessImage = updated
            applyMaterialMap(updated, keyPath: \.roughness)
        case .metallic:
            metallicImage = updated
            applyMaterialMap(updated, keyPath: \.metalness)
        }
    }

    private func applyMaterialMap(_ image: UIImage, keyPath: KeyPath<SCNMaterial, SCNMaterialProperty>) {
        scene.rootNode.enumerateChildNodes { node, _ in
            for mat in node.geometry?.materials ?? [] {
                mat[keyPath: keyPath].contents = image
            }
        }
    }

    private func load3DModel(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let asset = MDLAsset(url: url)
        let loadedScene = SCNScene(mdlAsset: asset)
        Self.attachStudioLighting(to: loadedScene)
        loadedScene.rootNode.enumerateChildNodes { node, _ in
            for mat in node.geometry?.materials ?? [] {
                mat.lightingModel = .physicallyBased
                mat.diffuse.contents = diffuseImage
                mat.roughness.contents = roughnessImage
                mat.metalness.contents = metallicImage
            }
        }
        self.scene = loadedScene
    }

    private func exportUSDZ() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PaintedModel.usdz")
        if scene.write(to: url, options: nil, delegate: nil, progressHandler: nil) {
            exportedFileURL = url
        }
    }

    private func exportTexturePNG() {
        let img: UIImage = {
            switch activeChannel {
            case .baseColor: return diffuseImage
            case .roughness: return roughnessImage
            case .metallic: return metallicImage
            }
        }()
        if let data = img.pngData() {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Texture_\(activeChannel.rawValue).png")
            try? data.write(to: url, options: [.atomic])
            exportedFileURL = url
        }
    }

    private static func makeDefaultScene(diffuse: UIImage, roughness: UIImage, metallic: UIImage) -> SCNScene {
        let scene = SCNScene()
        let sphere = SCNSphere(radius: 1.2)
        sphere.segmentCount = 64
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = diffuse
        mat.roughness.contents = roughness
        mat.metalness.contents = metallic
        sphere.materials = [mat]

        let node = SCNNode(geometry: sphere)
        scene.rootNode.addChildNode(node)
        attachStudioLighting(to: scene)
        return scene
    }

    private static func attachStudioLighting(to scene: SCNScene) {
        let camNode = SCNNode()
        camNode.camera = SCNCamera()
        camNode.position = SCNVector3(0, 0, 4.0)
        scene.rootNode.addChildNode(camNode)

        let keyLight = SCNNode()
        keyLight.name = "StudioKeyLight"
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 1200
        keyLight.position = SCNVector3(3, 4, 5)
        scene.rootNode.addChildNode(keyLight)

        let amb = SCNNode()
        amb.light = SCNLight()
        amb.light?.type = .ambient
        amb.light?.intensity = 350
        scene.rootNode.addChildNode(amb)
    }

    private static func makeSolidTexture(color: UIColor, size: Int) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
    }
}

private struct SceneKitPaintableView: UIViewRepresentable {
    let scene: SCNScene
    let allowsCameraControl: Bool
    let onPaintUV: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPaintUV: onPaintUV) }

    func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.scene = scene
        scnView.allowsCameraControl = allowsCameraControl
        scnView.backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePaint(_:)))
        pan.maximumNumberOfTouches = 1
        scnView.addGestureRecognizer(pan)
        context.coordinator.scnView = scnView
        return scnView
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        if uiView.scene !== scene { uiView.scene = scene }
        uiView.allowsCameraControl = allowsCameraControl
    }

    final class Coordinator: NSObject {
        weak var scnView: SCNView?
        let onPaintUV: (CGPoint) -> Void

        init(onPaintUV: @escaping (CGPoint) -> Void) {
            self.onPaintUV = onPaintUV
        }

        @objc func handlePaint(_ gesture: UIPanGestureRecognizer) {
            guard let view = scnView, !view.allowsCameraControl else { return }
            let loc = gesture.location(in: view)
            let hits = view.hitTest(loc, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue])
            if let hit = hits.first {
                let uv = hit.textureCoordinates(withMappingChannel: 0)
                onPaintUV(uv)
            }
        }
    }
}

private struct ThreeDShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
