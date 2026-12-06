import SwiftUI

public enum QuickMenuAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case undo = "Undo"
    case redo = "Redo"
    case newLayer = "New Layer"
    case clearLayer = "Clear Layer"
    case flipHorizontal = "Flip Horizontal"
    case fitScreen = "Fit Canvas"

    public var id: String { rawValue }
    public var iconName: String {
        switch self {
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        case .newLayer: return "plus.square.on.square"
        case .clearLayer: return "trash"
        case .flipHorizontal: return "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .fitScreen: return "arrow.up.left.and.arrow.down.right"
        }
    }
}

/// Customisable 6-slot radial QuickMenu + Keyboard Shortcut Cheat Sheet.
public struct QuickMenuOverlay: View {
    public let actions: [QuickMenuAction]
    public let onSelect: (QuickMenuAction) -> Void
    public let onDismiss: () -> Void

    public init(
        actions: [QuickMenuAction] = QuickMenuAction.allCases,
        onSelect: @escaping (QuickMenuAction) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.actions = actions
        self.onSelect = onSelect
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            ZStack {
                Circle()
                    .fill(StudioTheme.panelPrimary.opacity(0.95))
                    .frame(width: 72, height: 72)
                    .overlay(
                        Button { onDismiss() } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(StudioTheme.textPrimary)
                        }
                    )

                ForEach(Array(actions.prefix(6).enumerated()), id: \.offset) { idx, action in
                    let angle = (Double(idx) / 6.0) * (2.0 * .pi) - (.pi / 2.0)
                    let radius: CGFloat = 128
                    Button {
                        onSelect(action)
                        onDismiss()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: action.iconName)
                                .font(.subheadline)
                            Text(action.rawValue)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(width: 96, height: 48)
                        .background(StudioTheme.panelElevated)
                        .foregroundStyle(StudioTheme.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(StudioTheme.borderActive))
                    }
                    .offset(
                        x: cos(angle) * radius,
                        y: sin(angle) * radius
                    )
                }
            }
        }
    }
}

public struct KeyboardShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let shortcuts: [(String, String)] = [
        ("⌘ Z", "Undo"),
        ("⇧ ⌘ Z", "Redo"),
        ("B", "Brush Tool"),
        ("E", "Eraser Tool"),
        ("S", "Smudge Tool"),
        ("[ / ]", "Decrease / Increase Brush Size"),
        ("⌘ S", "Save Document Now"),
        ("⌘ 0", "Fit Canvas to Screen"),
        ("⌘ 1", "Zoom to 100%"),
        ("⌘ D", "Deselect All"),
        ("⌘ C / ⌘ V", "Copy / Paste Layer or Selection")
    ]

    public init() {}

    public var body: some View {
        NavigationStack {
            List(shortcuts, id: \.0) { key, desc in
                HStack {
                    Text(desc)
                        .foregroundStyle(StudioTheme.textPrimary)
                    Spacer()
                    Text(key)
                        .font(.caption.monospaced().bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(StudioTheme.panelElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .navigationTitle("Keyboard Shortcuts")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
