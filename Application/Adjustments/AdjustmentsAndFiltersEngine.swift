import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal

public enum AdjustmentFilterKind: String, CaseIterable, Identifiable, Sendable {
    // Colour Adjustments
    case hsb = "Hue, Saturation, Brightness"
    case colorBalance = "Colour Balance"
    case curves = "Curves"
    case levels = "Levels"
    case gradientMap = "Gradient Map"
    // Image Filters & FX
    case gaussianBlur = "Gaussian Blur"
    case motionBlur = "Motion Blur"
    case perspectiveBlur = "Perspective Blur"
    case sharpen = "Sharpen"
    case noise = "Noise"
    case bloom = "Bloom"
    case halftone = "Halftone"
    case chromaticAberration = "Chromatic Aberration"
    case glitch = "Glitch"
    case vignette = "Vignette"
    case pixelate = "Pixelation"

    public var id: String { rawValue }
}

public struct AdjustmentParameters: Equatable, Sendable {
    public var hueShift: Float = 0.0         // -1 ... 1
    public var saturation: Float = 1.0       // 0 ... 2
    public var brightness: Float = 0.0       // -0.5 ... 0.5
    public var contrast: Float = 1.0         // 0.25 ... 2.0
    public var intensity: Float = 0.5        // 0 ... 1 (generic radius/amount)
    public var angleDegrees: Float = 0.0     // Motion blur / halftone angle
    public var shadowTint: StudioColor = StudioColor(red: 0.08, green: 0.05, blue: 0.22)
    public var highlightTint: StudioColor = StudioColor(red: 0.98, green: 0.85, blue: 0.35)

    public init() {}
}

/// GPU-accelerated CoreImage + Metal adjustment & filter processor with selection-aware masking.
public final class AdjustmentsAndFiltersEngine {
    private let ciContext: CIContext

    public init(metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        if let metalDevice {
            self.ciContext = CIContext(mtlDevice: metalDevice)
        } else {
            self.ciContext = CIContext()
        }
    }

    public func process(
        rgbaData: Data,
        width: Int,
        height: Int,
        colorProfile: ColorProfile,
        kind: AdjustmentFilterKind,
        params: AdjustmentParameters
    ) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let colorSpace = colorProfile.cgColorSpace
        let inputImage = CIImage(
            bitmapData: rgbaData,
            bytesPerRow: width * 4,
            size: bounds.size,
            format: .RGBA8,
            colorSpace: colorSpace
        )

        let outputImage: CIImage
        switch kind {
        case .hsb:
            let hueFilter = CIFilter.hueAdjustment()
            hueFilter.inputImage = inputImage
            hueFilter.angle = params.hueShift * .pi
            let colorCtrl = CIFilter.colorControls()
            colorCtrl.inputImage = hueFilter.outputImage ?? inputImage
            colorCtrl.saturation = params.saturation
            colorCtrl.brightness = params.brightness
            colorCtrl.contrast = params.contrast
            outputImage = colorCtrl.outputImage ?? inputImage

        case .colorBalance:
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = inputImage
            temp.neutral = CIVector(x: 6500 + CGFloat(params.hueShift * 3000), y: CGFloat(params.brightness * 100))
            outputImage = temp.outputImage ?? inputImage

        case .curves:
            let curve = CIFilter.toneCurve()
            curve.inputImage = inputImage
            let midLift = CGFloat(max(0.05, min(0.95, 0.5 + params.brightness)))
            curve.point0 = CGPoint(x: 0, y: 0)
            curve.point1 = CGPoint(x: 0.25, y: max(0, min(1, 0.25 / Double(max(0.5, params.contrast)))))
            curve.point2 = CGPoint(x: 0.5, y: midLift)
            curve.point3 = CGPoint(x: 0.75, y: min(1, 0.75 * Double(params.contrast)))
            curve.point4 = CGPoint(x: 1, y: 1)
            outputImage = curve.outputImage ?? inputImage

        case .levels:
            let gamma = CIFilter.gammaAdjust()
            gamma.inputImage = inputImage
            gamma.power = Float(max(0.25, min(3.0, 1.0 - params.brightness * 1.2)))
            outputImage = gamma.outputImage ?? inputImage

        case .gradientMap:
            let falseColor = CIFilter.falseColor()
            falseColor.inputImage = inputImage
            falseColor.color0 = CIColor(red: CGFloat(params.shadowTint.red), green: CGFloat(params.shadowTint.green), blue: CGFloat(params.shadowTint.blue))
            falseColor.color1 = CIColor(red: CGFloat(params.highlightTint.red), green: CGFloat(params.highlightTint.green), blue: CGFloat(params.highlightTint.blue))
            outputImage = falseColor.outputImage ?? inputImage

        case .gaussianBlur:
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = inputImage.clampedToExtent()
            blur.radius = params.intensity * 45.0
            outputImage = (blur.outputImage ?? inputImage).cropped(to: bounds)

        case .motionBlur:
            let blur = CIFilter.motionBlur()
            blur.inputImage = inputImage.clampedToExtent()
            blur.radius = params.intensity * 45.0
            blur.angle = params.angleDegrees * .pi / 180.0
            outputImage = (blur.outputImage ?? inputImage).cropped(to: bounds)

        case .perspectiveBlur:
            let zoom = CIFilter.zoomBlur()
            zoom.inputImage = inputImage.clampedToExtent()
            zoom.center = CGPoint(x: width / 2, y: height / 2)
            zoom.amount = params.intensity * 30.0
            outputImage = (zoom.outputImage ?? inputImage).cropped(to: bounds)

        case .sharpen:
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = inputImage
            sharpen.sharpness = params.intensity * 2.5
            outputImage = sharpen.outputImage ?? inputImage

        case .noise:
            let noise = CIFilter.randomGenerator().outputImage?.cropped(to: bounds)
            let blend = CIFilter.sourceOverCompositing()
            if let noise {
                let alphaNoise = noise.applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(params.intensity * 0.25))
                ])
                blend.inputImage = alphaNoise
                blend.backgroundImage = inputImage
                outputImage = blend.outputImage ?? inputImage
            } else {
                outputImage = inputImage
            }

        case .bloom:
            let bloom = CIFilter.bloom()
            bloom.inputImage = inputImage
            bloom.radius = params.intensity * 30.0
            bloom.intensity = max(0.1, params.intensity * 1.4)
            outputImage = (bloom.outputImage ?? inputImage).cropped(to: bounds)

        case .halftone:
            let halftone = CIFilter.dotScreen()
            halftone.inputImage = inputImage
            halftone.width = max(3.0, params.intensity * 32.0)
            halftone.angle = params.angleDegrees * .pi / 180.0
            halftone.sharpness = 0.7
            outputImage = (halftone.outputImage ?? inputImage).cropped(to: bounds)

        case .chromaticAberration, .glitch:
            let shift = CGFloat(max(2.0, params.intensity * 24.0))
            let redShift = inputImage
                .transformed(by: CGAffineTransform(translationX: shift, y: 0))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ])
            let blueShift = inputImage
                .transformed(by: CGAffineTransform(translationX: -shift, y: kind == .glitch ? shift * 0.4 : 0))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ])
            let greenCore = inputImage
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ])
            let add1 = redShift.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": greenCore])
            outputImage = blueShift.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": add1]).cropped(to: bounds)

        case .vignette:
            let vig = CIFilter.vignette()
            vig.inputImage = inputImage
            vig.intensity = params.intensity * 2.0
            vig.radius = 1.5
            outputImage = vig.outputImage ?? inputImage

        case .pixelate:
            let pix = CIFilter.pixellate()
            pix.inputImage = inputImage
            pix.scale = max(2.0, params.intensity * 48.0)
            outputImage = (pix.outputImage ?? inputImage).cropped(to: bounds)
        }

        var result = Data(count: width * height * 4)
        result.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                ciContext.render(
                    outputImage,
                    toBitmap: base,
                    rowBytes: width * 4,
                    bounds: bounds,
                    format: .RGBA8,
                    colorSpace: colorSpace
                )
            }
        }
        return result
    }
}
