import Foundation
import simd

/// Performs ColorDrop contiguous flood fill (with threshold & reference-layer boundary sampling) and Eyedropper sampling.
public enum ColorDropEngine {
    public static func samplePixelColor(
        from rgbaData: Data,
        x: Int,
        y: Int,
        width: Int,
        height: Int
    ) -> StudioColor? {
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        let off = (y * width + x) * 4
        guard off + 3 < rgbaData.count else { return nil }
        return rgbaData.withUnsafeBytes { ptr -> StudioColor in
            let p = ptr.baseAddress!.assumingMemoryBound(to: UInt8.self)
            let a = Float(p[off + 3]) / 255.0
            if a <= 0.001 { return .clear }
            // Unpremultiply
            let r = min(1.0, (Float(p[off]) / 255.0) / a)
            let g = min(1.0, (Float(p[off + 1]) / 255.0) / a)
            let b = min(1.0, (Float(p[off + 2]) / 255.0) / a)
            return StudioColor(red: r, green: g, blue: b, alpha: a)
        }
    }

    public static func fillEntireLayer(
        width: Int,
        height: Int,
        color: StudioColor
    ) -> Data {
        var out = Data(count: width * height * 4)
        let r = UInt8(max(0, min(255, (color.red * color.alpha * 255).rounded())))
        let g = UInt8(max(0, min(255, (color.green * color.alpha * 255).rounded())))
        let b = UInt8(max(0, min(255, (color.blue * color.alpha * 255).rounded())))
        let a = UInt8(max(0, min(255, (color.alpha * 255).rounded())))
        out.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<(width * height) {
                let off = i * 4
                base[off] = r
                base[off + 1] = g
                base[off + 2] = b
                base[off + 3] = a
            }
        }
        return out
    }

    /// Flood-fills targetRGBA at (seedX, seedY) using samplingRGBA (same layer or Reference layer) for boundary detection.
    public static func floodFill(
        targetRGBA: Data,
        samplingRGBA: Data,
        width: Int,
        height: Int,
        seedX: Int,
        seedY: Int,
        fillColor: StudioColor,
        threshold: Float = 0.15
    ) -> Data {
        guard seedX >= 0, seedX < width, seedY >= 0, seedY < height else { return targetRGBA }
        var output = targetRGBA
        let tol = Int(max(0, min(1, threshold)) * 255.0 * 3.0)

        let fillR = UInt8(max(0, min(255, (fillColor.red * fillColor.alpha * 255).rounded())))
        let fillG = UInt8(max(0, min(255, (fillColor.green * fillColor.alpha * 255).rounded())))
        let fillB = UInt8(max(0, min(255, (fillColor.blue * fillColor.alpha * 255).rounded())))
        let fillA = UInt8(max(0, min(255, (fillColor.alpha * 255).rounded())))

        samplingRGBA.withUnsafeBytes { sampPtr in
            output.withUnsafeMutableBytes { dstPtr in
                guard let samp = sampPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

                let seedIdx = seedY * width + seedX
                let seedOff = seedIdx * 4
                let sr = Int(samp[seedOff]), sg = Int(samp[seedOff + 1]), sb = Int(samp[seedOff + 2]), sa = Int(samp[seedOff + 3])

                var visited = [Bool](repeating: false, count: width * height)
                var queue: [Int] = [seedIdx]
                visited[seedIdx] = true
                var head = 0

                while head < queue.count {
                    let cur = queue[head]
                    head += 1
                    let off = cur * 4

                    let diff = abs(Int(samp[off]) - sr) + abs(Int(samp[off + 1]) - sg)
                             + abs(Int(samp[off + 2]) - sb) + abs(Int(samp[off + 3]) - sa)
                    if diff > tol { continue }

                    dst[off] = fillR
                    dst[off + 1] = fillG
                    dst[off + 2] = fillB
                    dst[off + 3] = fillA

                    let cx = cur % width
                    let cy = cur / width
                    if cx > 0 { let n = cur - 1; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cx + 1 < width { let n = cur + 1; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cy > 0 { let n = cur - width; if !visited[n] { visited[n] = true; queue.append(n) } }
                    if cy + 1 < height { let n = cur + width; if !visited[n] { visited[n] = true; queue.append(n) } }
                }
            }
        }
        return output
    }
}
