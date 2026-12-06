import Foundation
import Combine

public enum LayerKind: String, Codable, Sendable {
    case raster
    case group
    case text
}

public struct TextLayerPayload: Codable, Equatable, Sendable {
    public var text: String
    public var fontName: String
    public var fontSize: Double
    public var letterSpacing: Double
    public var lineSpacing: Double
    public var color: StudioColor
    public var alignment: TextAlignmentOption
    public var isItalic: Bool
    public var isUnderlined: Bool

    public enum TextAlignmentOption: String, Codable, CaseIterable, Sendable {
        case leading, center, trailing
    }

    public init(
        text: String = "Text",
        fontName: String = "HelveticaNeue",
        fontSize: Double = 64,
        letterSpacing: Double = 0,
        lineSpacing: Double = 1.2,
        color: StudioColor = .black,
        alignment: TextAlignmentOption = .leading,
        isItalic: Bool = false,
        isUnderlined: Bool = false
    ) {
        self.text = text
        self.fontName = fontName
        self.fontSize = fontSize
        self.letterSpacing = letterSpacing
        self.lineSpacing = lineSpacing
        self.color = color
        self.alignment = alignment
        self.isItalic = isItalic
        self.isUnderlined = isUnderlined
    }
}

/// Represents a single layer or group header in the artwork document stack (ordered bottom-to-top).
public struct LayerItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var kind: LayerKind
    public var isVisible: Bool
    public var isLocked: Bool
    public var opacity: Float
    public var blendMode: LayerBlendMode
    public var isAlphaLocked: Bool
    public var isClippingMask: Bool
    public var isReference: Bool
    public var isDrawingAssistEnabled: Bool
    public var maskLayerID: UUID?
    public var parentGroupID: UUID?
    public var isGroupExpanded: Bool
    public var textPayload: TextLayerPayload?
    public var createdAt: Date
    public var modifiedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        kind: LayerKind = .raster,
        isVisible: Bool = true,
        isLocked: Bool = false,
        opacity: Float = 1.0,
        blendMode: LayerBlendMode = .normal,
        isAlphaLocked: Bool = false,
        isClippingMask: Bool = false,
        isReference: Bool = false,
        isDrawingAssistEnabled: Bool = false,
        maskLayerID: UUID? = nil,
        parentGroupID: UUID? = nil,
        isGroupExpanded: Bool = true,
        textPayload: TextLayerPayload? = nil,
        createdAt: Date = Date(),
        modifiedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.opacity = max(0, min(1, opacity))
        self.blendMode = blendMode
        self.isAlphaLocked = isAlphaLocked
        self.isClippingMask = isClippingMask
        self.isReference = isReference
        self.isDrawingAssistEnabled = isDrawingAssistEnabled
        self.maskLayerID = maskLayerID
        self.parentGroupID = parentGroupID
        self.isGroupExpanded = isGroupExpanded
        self.textPayload = textPayload
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

/// Manages the ordered layer hierarchy (index 0 = bottommost layer, last = topmost layer).
public final class LayerStackModel: ObservableObject {
    @Published public private(set) var layers: [LayerItem]
    @Published public var activeLayerID: UUID?
    @Published public var selectedLayerIDs: Set<UUID>

    public init(layers: [LayerItem] = [], activeLayerID: UUID? = nil) {
        if layers.isEmpty {
            let initial = LayerItem(name: "Layer 1")
            self.layers = [initial]
            self.activeLayerID = initial.id
            self.selectedLayerIDs = [initial.id]
        } else {
            let resolvedActiveID = activeLayerID ?? layers.last?.id
            self.layers = layers
            self.activeLayerID = resolvedActiveID
            self.selectedLayerIDs = resolvedActiveID.map { [$0] } ?? []
        }
    }

    public var activeLayer: LayerItem? {
        guard let activeLayerID else { return nil }
        return layers.first { $0.id == activeLayerID }
    }

    public func index(of layerID: UUID) -> Int? {
        layers.firstIndex { $0.id == layerID }
    }

    public func replaceAll(with newLayers: [LayerItem], activeID: UUID?) {
        self.layers = newLayers
        self.activeLayerID = activeID ?? newLayers.last?.id
        self.selectedLayerIDs = self.activeLayerID.map { [$0] } ?? []
    }

    @discardableResult
    public func addLayer(name: String? = nil, kind: LayerKind = .raster, above targetID: UUID? = nil, textPayload: TextLayerPayload? = nil) -> LayerItem {
        let nextNumber = layers.filter { $0.kind == .raster }.count + 1
        let item = LayerItem(name: name ?? "Layer \(nextNumber)", kind: kind, textPayload: textPayload)
        if let targetID, let idx = index(of: targetID) {
            layers.insert(item, at: idx + 1)
        } else {
            layers.append(item)
        }
        activeLayerID = item.id
        selectedLayerIDs = [item.id]
        return item
    }

    public func insertLayer(_ item: LayerItem, at index: Int) {
        let clamped = max(0, min(layers.count, index))
        layers.insert(item, at: clamped)
        activeLayerID = item.id
        selectedLayerIDs = [item.id]
    }

    @discardableResult
    public func deleteLayer(id: UUID) -> LayerItem? {
        guard layers.count > 1, let idx = index(of: id) else { return nil }
        let removed = layers.remove(at: idx)
        // Detach any children if deleting a group
        for i in layers.indices where layers[i].parentGroupID == id {
            layers[i].parentGroupID = nil
        }
        selectedLayerIDs.remove(id)
        if activeLayerID == id {
            let fallbackIndex = min(idx, layers.count - 1)
            activeLayerID = layers[fallbackIndex].id
            selectedLayerIDs = activeLayerID.map { [$0] } ?? []
        }
        return removed
    }

    public func renameLayer(id: UUID, newName: String) {
        guard let idx = index(of: id) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        layers[idx].name = trimmed
        layers[idx].modifiedAt = Date()
    }

    public func setVisibility(id: UUID, isVisible: Bool) {
        guard let idx = index(of: id) else { return }
        layers[idx].isVisible = isVisible
        layers[idx].modifiedAt = Date()
    }

    public func setLocked(id: UUID, isLocked: Bool) {
        guard let idx = index(of: id) else { return }
        layers[idx].isLocked = isLocked
        layers[idx].modifiedAt = Date()
    }

    public func setOpacity(id: UUID, opacity: Float) {
        guard let idx = index(of: id) else { return }
        layers[idx].opacity = max(0, min(1, opacity))
        layers[idx].modifiedAt = Date()
    }

    public func setBlendMode(id: UUID, blendMode: LayerBlendMode) {
        guard let idx = index(of: id) else { return }
        layers[idx].blendMode = blendMode
        layers[idx].modifiedAt = Date()
    }

    public func setAlphaLock(id: UUID, enabled: Bool) {
        guard let idx = index(of: id) else { return }
        layers[idx].isAlphaLocked = enabled
        layers[idx].modifiedAt = Date()
    }

    public func setClippingMask(id: UUID, enabled: Bool) {
        guard let idx = index(of: id) else { return }
        layers[idx].isClippingMask = enabled
        layers[idx].modifiedAt = Date()
    }

    public func setReference(id: UUID, enabled: Bool) {
        for i in layers.indices {
            layers[i].isReference = (layers[i].id == id) ? enabled : false
        }
    }

    public func moveLayer(fromIndex: Int, toIndex: Int) {
        guard fromIndex != toIndex,
              layers.indices.contains(fromIndex),
              toIndex >= 0, toIndex <= layers.count else { return }
        let item = layers.remove(at: fromIndex)
        let target = toIndex > fromIndex ? toIndex - 1 : toIndex
        layers.insert(item, at: max(0, min(layers.count, target)))
    }

    @discardableResult
    public func groupSelectedLayers(name: String = "New Group") -> LayerItem? {
        let targets = layers.filter { selectedLayerIDs.contains($0.id) && $0.kind != .group }
        guard !targets.isEmpty, let firstTargetIdx = layers.firstIndex(where: { selectedLayerIDs.contains($0.id) }) else {
            return nil
        }
        let group = LayerItem(name: name, kind: .group)
        layers.insert(group, at: firstTargetIdx)
        for i in layers.indices where selectedLayerIDs.contains(layers[i].id) && layers[i].id != group.id {
            layers[i].parentGroupID = group.id
        }
        activeLayerID = group.id
        return group
    }

    public func ungroup(groupID: UUID) {
        guard let idx = index(of: groupID), layers[idx].kind == .group else { return }
        for i in layers.indices where layers[i].parentGroupID == groupID {
            layers[i].parentGroupID = nil
        }
        layers.remove(at: idx)
        if activeLayerID == groupID {
            activeLayerID = layers.last?.id
        }
    }
}
