import SwiftUI
import MetalKit
import UIKit

public enum ActivePaintingTool: String, CaseIterable, Identifiable, Sendable {
    case brush = "Brush"
    case smudge = "Smudge"
    case eraser = "Eraser"
    public var id: String { rawValue }
}

/// UIKit MTKView host capturing 240Hz Apple Pencil coalesced touches, multi-touch canvas gestures, and Pencil Pro actions.
public final class StudioMetalCanvasUIView: MTKView, UIGestureRecognizerDelegate, UIPencilInteractionDelegate {
    public var renderer: TiledCanvasRenderer?
    public var viewport: CanvasViewportController?
    public var preferences: StudioPreferences?
    public var onBeginStroke: ((StrokeInputSample) -> [BrushDab])?
    public var onContinueStroke: ((StrokeInputSample) -> [BrushDab])?
    public var onEndStroke: (() -> Void)?
    public var onTwoFingerUndo: (() -> Void)?
    public var onThreeFingerRedo: (() -> Void)?
    public var onLongPressQuickMenu: (() -> Void)?
    public var onPencilDoubleTap: (() -> Void)?

    private var activeDrawingTouch: UITouch?
    private var initialPanOffset: CGPoint = .zero
    private var initialZoomScale: CGFloat = 1.0
    private var initialRotation: CGFloat = 0.0

    public override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        configureView()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    private func configureView() {
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        framebufferOnly = false
        preferredFramesPerSecond = 120
        enableSetNeedsDisplay = false
        isPaused = false

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        pan.delegate = self

        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        rotate.delegate = self

        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerTap.numberOfTapsRequired = 1

        let threeFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap(_:)))
        threeFingerTap.numberOfTouchesRequired = 3
        threeFingerTap.numberOfTapsRequired = 1

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.55

        addGestureRecognizer(pinch)
        addGestureRecognizer(pan)
        addGestureRecognizer(rotate)
        addGestureRecognizer(twoFingerTap)
        addGestureRecognizer(threeFingerTap)
        addGestureRecognizer(longPress)

        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        addInteraction(pencilInteraction)
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer || otherGestureRecognizer is UILongPressGestureRecognizer {
            return false
        }
        return true
    }

    // MARK: - Touch & Apple Pencil Drawing

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeDrawingTouch == nil else { return }
        guard let candidate = selectDrawingTouch(from: touches) else { return }
        activeDrawingTouch = candidate

        guard let renderer, let viewport else { return }
        let canvasSize = CGSize(width: renderer.document.canvasSpec.widthPx, height: renderer.document.canvasSpec.heightPx)
        let gamma = preferences?.settings.pressureSensitivityCurveGamma ?? 1.0

        let sample = PencilInputNormalizer.sample(from: candidate, in: self, viewport: viewport, canvasSize: canvasSize, pressureGamma: gamma)
        _ = onBeginStroke?(sample)
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeDrawingTouch, touches.contains(active) else { return }
        guard let renderer, let viewport else { return }

        let canvasSize = CGSize(width: renderer.document.canvasSpec.widthPx, height: renderer.document.canvasSpec.heightPx)
        let gamma = preferences?.settings.pressureSensitivityCurveGamma ?? 1.0
        let coalesced = event?.coalescedTouches(for: active) ?? [active]

        for touch in coalesced {
            let sample = PencilInputNormalizer.sample(from: touch, in: self, viewport: viewport, canvasSize: canvasSize, pressureGamma: gamma)
            _ = onContinueStroke?(sample)
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeDrawingTouch, touches.contains(active) else { return }
        activeDrawingTouch = nil
        onEndStroke?()
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let active = activeDrawingTouch, touches.contains(active) else { return }
        activeDrawingTouch = nil
        onEndStroke?()
    }

    private func selectDrawingTouch(from touches: Set<UITouch>) -> UITouch? {
        if let pencil = touches.first(where: { $0.type == .pencil }) {
            return pencil
        }
        let pencilOnly = preferences?.settings.pencilOnlyDrawing ?? false
        if pencilOnly {
            return nil
        }
        return touches.first(where: { $0.type == .direct })
    }

    // MARK: - Navigation & Undo Gestures

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard let viewport else { return }
        if recognizer.state == .began {
            initialZoomScale = viewport.zoomScale
        } else if recognizer.state == .changed {
            let next = initialZoomScale * recognizer.scale
            viewport.zoomScale = max(viewport.minZoom, min(viewport.maxZoom, next))
        }
    }

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        guard let viewport else { return }
        if recognizer.state == .began {
            initialPanOffset = viewport.panOffset
        } else if recognizer.state == .changed {
            let t = recognizer.translation(in: self)
            viewport.panOffset = CGPoint(x: initialPanOffset.x + t.x, y: initialPanOffset.y + t.y)
        }
    }

    @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
        guard let viewport else { return }
        if recognizer.state == .began {
            initialRotation = viewport.rotationRadians
        } else if recognizer.state == .changed {
            viewport.rotationRadians = initialRotation + recognizer.rotation
        }
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        if preferences?.settings.twoFingerTapAction == .undo {
            onTwoFingerUndo?()
        }
    }

    @objc private func handleThreeFingerTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        if preferences?.settings.threeFingerTapAction == .redo {
            onThreeFingerRedo?()
        }
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPressQuickMenu?()
    }

    // MARK: - UIPencilInteractionDelegate

    public func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        onPencilDoubleTap?()
    }
}

public struct MetalCanvasRepresentable: UIViewRepresentable {
    public let renderer: TiledCanvasRenderer
    public let viewport: CanvasViewportController
    public let preferences: StudioPreferences
    public let onBeginStroke: (StrokeInputSample) -> [BrushDab]
    public let onContinueStroke: (StrokeInputSample) -> [BrushDab]
    public let onEndStroke: () -> Void
    public let onUndo: () -> Void
    public let onRedo: () -> Void
    public let onLongPressQuickMenu: () -> Void
    public let onPencilDoubleTap: () -> Void

    public func makeUIView(context: Context) -> StudioMetalCanvasUIView {
        let view = StudioMetalCanvasUIView(frame: .zero, device: renderer.metalContext.device)
        view.delegate = renderer
        view.renderer = renderer
        view.viewport = viewport
        view.preferences = preferences
        view.onBeginStroke = onBeginStroke
        view.onContinueStroke = onContinueStroke
        view.onEndStroke = onEndStroke
        view.onTwoFingerUndo = onUndo
        view.onThreeFingerRedo = onRedo
        view.onLongPressQuickMenu = onLongPressQuickMenu
        view.onPencilDoubleTap = onPencilDoubleTap
        return view
    }

    public func updateUIView(_ uiView: StudioMetalCanvasUIView, context: Context) {
        uiView.renderer = renderer
        uiView.viewport = viewport
        uiView.preferences = preferences
    }
}
