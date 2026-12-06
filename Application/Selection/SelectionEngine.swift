import Foundation
import Combine
import CoreGraphics
import CoreImage

public enum SelectionMode: String, CaseIterable, Identifiable, Sendable {
    case freehand = "Freehand"
    case rectangle = "Rectangle"
    case ellipse = "Ellipse"
    case polygon = "Polygon"
    case automatic = "Automatic"
    case colorRange = "Colour"
    public var id: String { rawValue }
}

public enum SelectionBooleanOp: String, CaseIterable, Identifiable, Sendable {
    case replace = "Replace"
    case add = "Add"
    case subtract = "Subtract"
    case intersect = "Intersect"
    public var id: String { rawValue }
}

/// Rasterized selection alpha mask (0..255 per canvas pixel).
public struct SelectionMask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var alphaBytes: [UInt8]

    public init(width: Int, height: Int, filledWith value: UInt8 = 0) {
        self.width = width
        self.height = height
        self.alphaBytes = [UInt8](repeating: value, count: max(1, width * height))
    }

    public func alphaAt(x: Int, y: Int) -> Float {
        guard x >= 0, x < width, y >= 0, y < height else { return 0 }
        return Float(alphaBytes[y * width + x]) / 255.0
    }

    public var hasSelection: Bool {
        alphaBytes.contains { $0 > 0 }
    }

    public mutating func invert() {
        for i in alphaBytes.indices {
            alphaBytes[i] = 255 &- alphaBytes[i]
        }
    }

    public mutating func combine(with incoming: SelectionMask, operation: SelectionBooleanOp) {
        guard incoming.width == width, incoming.height == height else { return }
        switch operation {
        case .replace:
            alphaBytes = incoming.alphaBytes
        case .add:
            for i in alphaBytes.indices {
                alphaBytes[i] = max(alphaBytes[i], incoming.alphaBytes[i])
            }
        case .subtract:
            for i in alphaBytes.indices {
                let a = Int(alphaBytes[i])
                let b = Int(incoming.alphaBytes[i])
                alphaBytes[i] = UInt8(max(0, a - b))
            }
        case .intersect:
            for i in alphaBytes.indices {
                alphaBytes[i] = min(alphaBytes[i], incoming.alphaBytes[i])
            }
        }
    }

    public mutating func feather(radius: Float) {
        guard radius > 0.5 else { return }
        let ciContext = CIContext()
        var data = Data(alphaBytes)
        let ciImage = CIImage(
            bitmapData: data,
            bytesPerRow: width,
            size: CGSize(width: width, height: height),
            format: .L8,
            colorSpace: nil
        )
        let blurred = ciImage
            .clampedToExtent()
            .applyingGaussianBlur(sigma: Double(radius))
            .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))

        data.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                ciContext.render(
                    blurred,
                    toBitmap: base,
                    rowBytes: width,
                    bounds: CGRect(x: 0, y: 0, width: width, height: height),
                    format: .L8,
                    colorSpace: nil
                )
            }
        }
        alphaBytes = [UInt8](data)
    }

    public mutating func expandOrContract(pixels: Int) {
        guard pixels != 0 else { return }
        let r = abs(pixels)
        let dilate = pixels > 0
        var next = alphaBytes
        for y in 0..<height {
            for x in 0..<width {
                var ext = dilate ? UInt8(0) : UInt8(255)
                let y0 = max(0, y - r), y1 = min(height - 1, y + r)
                let x0 = max(0, x - r), x1 = min(width - 1, x + r)
                for ny in y0...y1 {
                    for nx in x0...x1 {
                        let v = alphaBytes[ny * width + nx]
                        ext = dilate ? max(ext, v) : min(ext, v)
                    }
                }
                next[y * width + x] = ext
            }
        }
        alphaBytes = next
    }
}

@MainActor
public final class SelectionEngine: ObservableObject {
    @Published public var mode: SelectionMode = .freehand
    @Published public var booleanOp: SelectionBooleanOp = .replace
    @Published public var autoThreshold: Float = 0.12
    @Published public var activeMask: SelectionMask?
    @Published public var savedSelections: [String: SelectionMask] = [:]
    @Published public var clipboardRGBA: Data?

    public init() {}

    public func clear() {
        activeMask = nil
    }

    public func invert(canvasWidth: Int, canvasHeight: Int) {
        if activeMask == nil {
            activeMask = SelectionMask(width: canvasWidth, height: canvasHeight, filledWith: 255)
        } else {
            activeMask?.invert()
        }
    }

    public func applyPathSelection(points: [CGPoint], isEllipse: Bool, canvasWidth: Int, canvasHeight: Int) {
        guard points.count >= 2 else { return }
        var mask = SelectionMask(width: canvasWidth, height: canvasHeight)
        mask.alphaBytes.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: canvasWidth,
                height: canvasHeight,
                bitsPerComponent: 8,
                bytesPerRow: canvasWidth,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }

            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            if isEllipse, let first = points.first, let last = points.last {
                let rect = CGRect(
                    x: min(first.x, last.x),
                    y: CGFloat(canvasHeight) - max(first.y, last.y),
                    width: abs(last.x - first.x),
                    height: abs(last.y - first.y)
                )
                ctx.fillEllipse(in: rect)
            } else {
                ctx.beginPath()
                let flipped = points.map { CGPoint(x: $0.x, y: CGFloat(canvasHeight) - $0.y) }
                ctx.move(to: flipped[0])
                for pt in flipped.dropFirst() { ctx.addLine(to: pt) }
                ctx.closePath()
                ctx.fillPath()
            }
        }

        if let existing = activeMask, booleanOp != .replace {
            var updated = existing
            updated.combine(with: mask, operation: booleanOp)
            activeMask = updated
        } else {
            activeMask = mask
        }
    }

    public func applyColorSelection(
        from rgbaData: Data,
        seedX: Int,
        seedY: Int,
        width: Int,
        height: Int,
        contiguous: Bool
    ) {
        guard seedX >= 0, seedX < width, seedY >= 0, seedY < height else { return }
        let stride = width * 4
        var mask = SelectionMask(width: width, height: height)
        let tol = Int(autoThreshold * 255.0 * 1.732)

        rgbaData.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let seedOff = seedY * stride + seedX * 4
            let sr = Int(base[seedOff]), sg = Int(base[seedOff + 1]), sb = Int(base[seedOff + 2]), sa = Int(base[seedOff + 3])

            func matches(_ idx: Int) -> Bool {
                let off = idx * 4
                let dr = Int(base[off]) - sr
                let dg = Int(base[off + 1]) - sg
                let db = Int(base[off + 2]) - sb
                let da = Int(base[off + 3]) - sa
                return abs(dr) + abs(dg) + abs(db) + abs(da) <= tol * 2
            }

            if !contiguous {
                for i in 0..<(width * height) {
                    if matches(i) { mask.alphaBytes[i] = 255 }
                }
            } else {
                var visited = [Bool](repeating: false, count: width * height)
                var queue: [Int] = [seedY * width + seedX]
                visited[seedY * width + seedX] = true
                var head = 0
                while head < queue.count {
                    let cur = queue[head]
                    head += 1
                    if !matches(cur) { continue }
                    mask.alphaBytes[cur] = 255
                    let cx = cur % width
                    let cy = cur / width
                    if cx > 0 { let n = cur - 1; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cx + 1 < width { let n = cur + 1; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cy > 0 { let n = cur - width; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cy + 1 < height { let n = cur + width; if !visited[n] { visited[n] = true; queue.append(n) } }
                }
            }
        }

        if let existing = activeMask, booleanOp != .replace {
            var updated = existing
            updated.combine(with: mask, operation: booleanOp)
            activeMask = updated
        } else {
            activeMask = mask
        }
    }

    public func copySelection(from layerRGBA: Data, width: Int, height: Int) {
        guard let mask = activeMask, mask.hasSelection else {
            clipboardRGBA = layerRGBA
            return
        }
        var copied = Data(count: width * height * 4)
        layerRGBA.withUnsafeBytes { srcPtr in
            copied.withUnsafeMutableBytes { dstPtr in
                guard let src = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                for i in 0..<(width * height) {
                    let w = Float(mask.alphaBytes[i]) / 255.0
                    if w <= 0 { continue }
                    let off = i * 4
                    dst[off] = UInt8(Float(src[off]) * w)
                    dst[off + 1] = UInt8(Float(src[off + 1]) * w)
                    dst[off + 2] = UInt8(Float(src[off + 2]) * w)
                    dst[off + 3] = UInt8(Float(src[off + 3]) * w)
                }
            }
        }
        clipboardRGBA = copied
    }
}
