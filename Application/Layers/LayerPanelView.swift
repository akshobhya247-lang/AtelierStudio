import SwiftUI

public struct LayerPanelView: View {
    @ObservedObject public var document: ArtworkDocument
    @ObservedObject public var layerStack: LayerStackModel
    public let renderer: TiledCanvasRenderer?
    public let onExportLayer: (URL) -> Void

    @State private var renamingLayer: LayerItem?
    @State private var renameText: String = ""
    @State private var expandedOptionsLayerID: UUID?

    public init(
        document: ArtworkDocument,
        renderer: TiledCanvasRenderer? = nil,
        onExportLayer: @escaping (URL) -> Void = { _ in }
    ) {
        self.document = document
        self.layerStack = document.layerStack
        self.renderer = renderer
        self.onExportLayer = onExportLayer
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Layers")
                    .font(.headline)
                    .foregroundStyle(StudioTheme.textPrimary)
                Spacer()
                if layerStack.layers.count > 1, let renderer {
                    Button("Flatten") {
                        LayerOperationsService.flattenArtwork(document: document, renderer: renderer)
                    }
                    .font(.caption)
                }
                Button {
                    document.addLayerWithUndo()
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                        .padding(7)
                        .background(StudioTheme.accentBlue)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Add Layer")
            }

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(layerStack.layers.reversed()) { layer in
                        layerRow(layer)
                    }
                }
            }
            .frame(maxHeight: 420)
        }
        .padding(14)
        .frame(width: 340)
        .background(StudioTheme.panelPrimary)
        .alert("Rename Layer", isPresented: Binding(
            get: { renamingLayer != nil },
            set: { if !$0 { renamingLayer = nil } }
        )) {
            TextField("Layer Name", text: $renameText)
            Button("Save") {
                if let layer = renamingLayer {
                    document.mutateLayerWithUndo(actionName: "Rename Layer") { stack in
                        stack.renameLayer(id: layer.id, newName: renameText)
                    }
                }
                renamingLayer = nil
            }
            Button("Cancel", role: .cancel) { renamingLayer = nil }
        }
    }

    private func layerRow(_ layer: LayerItem) -> some View {
        let isActive = layerStack.activeLayerID == layer.id
        let isExpanded = expandedOptionsLayerID == layer.id

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                if layer.isClippingMask {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.accentBlue)
                }

                RoundedRectangle(cornerRadius: 5)
                    .fill(StudioTheme.panelElevated)
                    .frame(width: 38, height: 30)
                    .overlay {
                        Image(systemName: layer.kind == .group ? "folder" : (layer.kind == .text ? "textformat" : "square.on.square"))
                            .font(.caption)
                            .foregroundStyle(StudioTheme.textSecondary)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(layer.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(StudioTheme.textPrimary)
                            .lineLimit(1)
                        if layer.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundStyle(StudioTheme.accentAmber)
                        }
                        if layer.isAlphaLocked {
                            Text("α")
                                .font(.caption2.bold())
                                .foregroundStyle(StudioTheme.accentBlue)
                        }
                        if layer.isReference {
                            Text("REF")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(StudioTheme.accentAmber.opacity(0.25))
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                    }

                    Text("\(layer.blendMode.rawValue) • \(Int((layer.opacity * 100).rounded()))%")
                        .font(.caption2)
                        .foregroundStyle(StudioTheme.textSecondary)
                }

                Spacer()

                Button {
                    expandedOptionsLayerID = isExpanded ? nil : layer.id
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    document.mutateLayerWithUndo(actionName: "Toggle Visibility") { stack in
                        stack.setVisibility(id: layer.id, isVisible: !layer.isVisible)
                    }
                } label: {
                    Image(systemName: layer.isVisible ? "checkmark.square.fill" : "square")
                        .foregroundStyle(layer.isVisible ? StudioTheme.accentBlue : StudioTheme.textMuted)
                }
                .buttonStyle(.plain)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                layerStack.activeLayerID = layer.id
                layerStack.selectedLayerIDs = [layer.id]
            }
            .contextMenu {
                Button("Rename") {
                    renameText = layer.name
                    renamingLayer = layer
                }
                Button("Duplicate") {
                    document.duplicateLayerWithUndo(id: layer.id)
                }
                if let renderer, let idx = layerStack.index(of: layer.id), idx > 0 {
                    Button("Merge Down") {
                        LayerOperationsService.mergeDown(layerID: layer.id, document: document, renderer: renderer)
                    }
                }
                if let renderer {
                    Button("Clear Layer") {
                        LayerOperationsService.clearLayer(layerID: layer.id, document: document, renderer: renderer, selectionMask: nil)
                    }
                    Button("Export Layer PNG") {
                        if let url = LayerOperationsService.exportLayerPNG(layerID: layer.id, document: document, renderer: renderer) {
                            onExportLayer(url)
                        }
                    }
                }
                if layer.kind == .text, let renderer {
                    Button("Rasterise Text") {
                        TextLayerEngine.rasterizeTextLayer(layerID: layer.id, document: document, renderer: renderer)
                    }
                }
                Divider()
                Button(layer.isAlphaLocked ? "Disable Alpha Lock" : "Alpha Lock") {
                    document.mutateLayerWithUndo(actionName: "Alpha Lock") { stack in
                        stack.setAlphaLock(id: layer.id, enabled: !layer.isAlphaLocked)
                    }
                }
                Button(layer.isClippingMask ? "Release Clipping Mask" : "Clipping Mask") {
                    document.mutateLayerWithUndo(actionName: "Clipping Mask") { stack in
                        stack.setClippingMask(id: layer.id, enabled: !layer.isClippingMask)
                    }
                }
                Button(layer.isReference ? "Clear Reference" : "Set as Reference") {
                    document.mutateLayerWithUndo(actionName: "Reference Layer") { stack in
                        stack.setReference(id: layer.id, enabled: !layer.isReference)
                    }
                }
                Button(layer.isLocked ? "Unlock" : "Lock") {
                    document.mutateLayerWithUndo(actionName: "Lock Layer") { stack in
                        stack.setLocked(id: layer.id, isLocked: !layer.isLocked)
                    }
                }
                if let idx = layerStack.index(of: layer.id), idx < layerStack.layers.count - 1 {
                    Button("Move Up") {
                        document.mutateLayerWithUndo(actionName: "Reorder Layer") { stack in
                            stack.moveLayer(fromIndex: idx, toIndex: idx + 2)
                        }
                    }
                }
                if let idx = layerStack.index(of: layer.id), idx > 0 {
                    Button("Move Down") {
                        document.mutateLayerWithUndo(actionName: "Reorder Layer") { stack in
                            stack.moveLayer(fromIndex: idx, toIndex: idx - 1)
                        }
                    }
                }
                if layerStack.layers.count > 1 {
                    Button("Delete", role: .destructive) {
                        document.deleteLayerWithUndo(id: layer.id)
                    }
                }
            }

            if isExpanded {
                VStack(spacing: 8) {
                    HStack {
                        Text("Opacity")
                            .font(.caption)
                            .foregroundStyle(StudioTheme.textSecondary)
                        Slider(
                            value: Binding(
                                get: { Double(layer.opacity) },
                                set: { newVal in
                                    layerStack.setOpacity(id: layer.id, opacity: Float(newVal))
                                    document.markDirty()
                                }
                            ),
                            in: 0...1
                        )
                        Text("\(Int((layer.opacity * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 36, alignment: .trailing)
                    }

                    HStack {
                        Text("Blend Mode")
                            .font(.caption)
                            .foregroundStyle(StudioTheme.textSecondary)
                        Spacer()
                        Picker("Blend Mode", selection: Binding(
                            get: { layer.blendMode },
                            set: { newMode in
                                document.mutateLayerWithUndo(actionName: "Change Blend Mode") { stack in
                                    stack.setBlendMode(id: layer.id, blendMode: newMode)
                                }
                            }
                        )) {
                            ForEach(LayerBlendMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(10)
        .background(isActive ? StudioTheme.accentBlue.opacity(0.20) : StudioTheme.panelSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isActive ? StudioTheme.accentBlue : StudioTheme.borderSubtle, lineWidth: isActive ? 1.5 : 1)
        )
    }
}
