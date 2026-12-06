import UIKit
import simd

public enum PencilInputNormalizer {
    /// Converts a UIKit touch (Pencil or finger) into a normalized StrokeInputSample.
    @MainActor
    public static func sample(
        from touch: UITouch,
        in view: UIView,
        viewport: CanvasViewportController,
        canvasSize: CGSize,
        pressureGamma: Double
    ) -> StrokeInputSample {
        let viewPoint = touch.preciseLocation(in: view)
        let canvasPos = viewport.viewPointToCanvasPixel(viewPoint, canvasSize: canvasSize, viewSize: view.bounds.size)

        let rawPressure: Float
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            let linear = max(0.0, min(1.0, Double(touch.force / touch.maximumPossibleForce)))
            rawPressure = Float(pow(linear, max(0.2, min(3.0, pressureGamma))))
        } else {
            // Finger touch simulates comfortable mid-high pressure
            rawPressure = 0.72
        }

        let altitude: Float = touch.type == .pencil ? Float(touch.altitudeAngle) : (.pi / 2)
        let azimuth: Float = touch.type == .pencil ? Float(touch.azimuthAngle(in: view)) : 0

        var barrelRoll: Float = 0
        if #available(iOS 17.5, *), touch.type == .pencil {
            barrelRoll = Float(touch.rollAngle)
        }

        return StrokeInputSample(
            position: canvasPos,
            pressure: rawPressure,
            altitudeAngle: altitude,
            azimuthAngle: azimuth,
            rollAngle: barrelRoll,
            timestamp: touch.timestamp
        )
    }
}
