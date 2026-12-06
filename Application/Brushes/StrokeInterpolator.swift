import Foundation
import simd

public struct StrokeInputSample: Sendable {
    public var position: SIMD2<Float>
    public var pressure: Float
    public var altitudeAngle: Float
    public var azimuthAngle: Float
    public var rollAngle: Float
    public var timestamp: TimeInterval

    public init(
        position: SIMD2<Float>,
        pressure: Float,
        altitudeAngle: Float = .pi / 2,
        azimuthAngle: Float = 0,
        rollAngle: Float = 0,
        timestamp: TimeInterval = 0
    ) {
        self.position = position
        self.pressure = max(0.01, min(1.0, pressure))
        self.altitudeAngle = altitudeAngle
        self.azimuthAngle = azimuthAngle
        self.rollAngle = rollAngle
        self.timestamp = timestamp
    }
}

public struct BrushDab: Sendable {
    public let center: SIMD2<Float>
    public let radiusPx: Float
    public let rotationRad: Float
    public let color: StudioColor
    public let flow: Float
    public let hardness: Float
    public let grainScale: Float
    public let grainDepth: Float
    public let shapeKind: BrushShapeKind
    public let smudgeDelta: SIMD2<Float>
    public let wetDilution: Float
    public let wetCharge: Float
}

/// Converts raw stylus/touch samples into smoothed, evenly-spaced GPU BrushDabs.
public final class StrokeInterpolator {
    private var rawSamples: [StrokeInputSample] = []
    private var smoothedPosition: SIMD2<Float>?
    private var lastDabPosition: SIMD2<Float>?
    private var residualDistance: Float = 0
    private var accumulatedStrokeLength: Float = 0

    public init() {}

    public func beginStroke(at sample: StrokeInputSample, brush: BrushDefinition, color: StudioColor, sizePx: Float, opacity: Float) -> [BrushDab] {
        rawSamples = [sample]
        smoothedPosition = sample.position
        lastDabPosition = sample.position
        residualDistance = 0
        accumulatedStrokeLength = 0
        return emitScatteredDabs(
            from: sample,
            directionAngle: sample.azimuthAngle,
            smudgeDelta: .zero,
            brush: brush,
            color: color,
            sizePx: sizePx,
            opacity: opacity
        )
    }

    public func appendSample(_ sample: StrokeInputSample, brush: BrushDefinition, color: StudioColor, sizePx: Float, opacity: Float) -> [BrushDab] {
        guard let prevSmoothed = smoothedPosition else {
            return beginStroke(at: sample, brush: brush, color: color, sizePx: sizePx, opacity: opacity)
        }

        let smoothStrength = max(brush.streamline, brush.stabilisation * 0.85)
        let alpha = max(0.08, 1.0 - smoothStrength * 0.85)
        let filteredPos = prevSmoothed + (sample.position - prevSmoothed) * alpha
        smoothedPosition = filteredPos

        var filteredSample = sample
        filteredSample.position = filteredPos
        rawSamples.append(filteredSample)

        let anchor = lastDabPosition ?? prevSmoothed
        let delta = filteredPos - anchor
        let segLen = simd_length(delta)
        guard segLen > 0.001 else { return [] }

        let dirAngle = atan2(delta.y, delta.x)
        let dirNorm = delta / segLen
        let prevSample = rawSamples.count >= 2 ? rawSamples[rawSamples.count - 2] : filteredSample

        var dabs: [BrushDab] = []
        var walked: Float = 0

        let stepSize = max(1.0, sizePx * max(0.02, brush.spacing))
        var nextStep = stepSize - residualDistance

        while walked + nextStep <= segLen {
            walked += nextStep
            accumulatedStrokeLength += nextStep
            let t = walked / segLen
            let interpPos = anchor + delta * t
            let interpPressure = prevSample.pressure + (filteredSample.pressure - prevSample.pressure) * t
            let interpAlt = prevSample.altitudeAngle + (filteredSample.altitudeAngle - prevSample.altitudeAngle) * t

            var interpSample = filteredSample
            interpSample.position = interpPos
            interpSample.pressure = interpPressure
            interpSample.altitudeAngle = interpAlt

            let pullLen = min(14.0, stepSize * (1.2 + brush.wetMixPull * 2.0))
            let batch = emitScatteredDabs(
                from: interpSample,
                directionAngle: dirAngle,
                smudgeDelta: dirNorm * pullLen,
                brush: brush,
                color: color,
                sizePx: sizePx,
                opacity: opacity
            )
            dabs.append(contentsOf: batch)

            lastDabPosition = interpPos
            nextStep = stepSize
        }

        residualDistance = segLen - walked
        return dabs
    }

    public func endStroke() {
        rawSamples.removeAll()
        smoothedPosition = nil
        lastDabPosition = nil
        residualDistance = 0
        accumulatedStrokeLength = 0
    }

    private func emitScatteredDabs(
        from sample: StrokeInputSample,
        directionAngle: Float,
        smudgeDelta: SIMD2<Float>,
        brush: BrushDefinition,
        color: StudioColor,
        sizePx: Float,
        opacity: Float
    ) -> [BrushDab] {
        let count = max(1, brush.shapeCount)
        var out: [BrushDab] = []
        out.reserveCapacity(count)
        for _ in 0..<count {
            out.append(makeDab(
                from: sample,
                directionAngle: directionAngle,
                smudgeDelta: smudgeDelta,
                brush: brush,
                color: color,
                sizePx: sizePx,
                opacity: opacity
            ))
        }
        return out
    }

    private func makeDab(
        from sample: StrokeInputSample,
        directionAngle: Float,
        smudgeDelta: SIMD2<Float>,
        brush: BrushDefinition,
        color: StudioColor,
        sizePx: Float,
        opacity: Float
    ) -> BrushDab {
        let pScale = (1.0 - brush.pressureSizeResponse) + brush.pressureSizeResponse * sample.pressure
        let tiltFactor = max(0, min(1, 1.0 - (sample.altitudeAngle / (.pi * 0.5))))
        let tiltBoost = 1.0 + brush.tiltSizeResponse * tiltFactor * 1.4

        // Start taper ramp over first 40px when startTaper > 0
        var taperMultiplier: Float = 1.0
        if brush.startTaper > 0.01 {
            let rampDist = max(8.0, brush.startTaper * 120.0)
            let progress = min(1.0, accumulatedStrokeLength / rampDist)
            taperMultiplier = (1.0 - brush.taperSize) + brush.taperSize * progress
        }

        // Fall off exponential attenuation over stroke length
        var fallOffAlpha: Float = 1.0
        if brush.fallOff > 0.01 {
            let decayDist = max(40.0, (1.0 - brush.fallOff * 0.85) * 900.0)
            fallOffAlpha = max(0.0, 1.0 - (accumulatedStrokeLength / decayDist))
        }

        let finalRadius = max(0.5, (sizePx * 0.5) * pScale * tiltBoost * taperMultiplier)

        let pOpacity = (1.0 - brush.pressureOpacityResponse) + brush.pressureOpacityResponse * sample.pressure
        let pFlow = (1.0 - brush.pressureFlowResponse) + brush.pressureFlowResponse * sample.pressure

        // Colour dynamics jitter
        var finalColor = color
        if brush.hueJitter > 0.001 || brush.saturationJitter > 0.001 || brush.brightnessJitter > 0.001 {
            let hsb = color.hsbComponents
            let dh = brush.hueJitter > 0.001 ? Float.random(in: -brush.hueJitter...brush.hueJitter) * 0.5 : 0
            let ds = brush.saturationJitter > 0.001 ? Float.random(in: -brush.saturationJitter...brush.saturationJitter) * 0.5 : 0
            let db = brush.brightnessJitter > 0.001 ? Float.random(in: -brush.brightnessJitter...brush.brightnessJitter) * 0.5 : 0
            finalColor = StudioColor(
                hue: hsb.hue + dh,
                saturation: max(0, min(1, hsb.saturation + ds)),
                brightness: max(0, min(1, hsb.brightness + db)),
                alpha: color.alpha
            )
        }

        finalColor.alpha = max(0.0, min(1.0, finalColor.alpha * opacity * pOpacity * fallOffAlpha))

        var rotation: Float = 0
        if brush.tiltAngleAffectsRotation {
            rotation = sample.azimuthAngle + (brush.barrelRollEnabled ? sample.rollAngle : 0)
        } else if brush.shapeRotationFollowsStroke {
            rotation = directionAngle
        }

        var jitteredPos = sample.position
        let totalSpread = finalRadius * max(brush.jitter, brush.shapeScatter)
        if totalSpread > 0.001 {
            jitteredPos += SIMD2<Float>(
                Float.random(in: -totalSpread...totalSpread),
                Float.random(in: -totalSpread...totalSpread)
            )
        }

        return BrushDab(
            center: jitteredPos,
            radiusPx: finalRadius,
            rotationRad: rotation,
            color: finalColor,
            flow: max(0.01, min(1.0, brush.flow * pFlow)),
            hardness: brush.hardness,
            grainScale: brush.grainScale,
            grainDepth: brush.grainDepth,
            shapeKind: brush.shapeKind,
            smudgeDelta: smudgeDelta,
            wetDilution: brush.wetMixDilution,
            wetCharge: brush.wetMixCharge
        )
    }
}
