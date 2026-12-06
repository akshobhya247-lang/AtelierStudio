import Foundation
import Combine
import CoreGraphics
import simd

// MARK: - Drawing Guides & Symmetry Engine

public enum DrawingGuideType: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "Off"
    case grid2D = "2D Grid"
    case isometric = "Isometric"
    case perspective1Pt = "1-Point Perspective"
    case perspective2Pt = "2-Point Perspective"
    case perspective3Pt = "3-Point Perspective"
    case symmetryVertical = "Vertical Symmetry"
    case symmetryHorizontal = "Horizontal Symmetry"
    case symmetryQuadrant = "Quadrant Symmetry"
    case symmetryRadial = "Radial Symmetry"

    public var id: String { rawValue }
}

@MainActor
public final class DrawingGuideEngine: ObservableObject {
    @Published public var guideType: DrawingGuideType = .none
    @Published public var isAssistedDrawingEnabled: Bool = false
    @Published public var guideOpacity: Double = 0.45
    @Published public var gridSpacingPx: Double = 128.0
    @Published public var radialSegments: Int = 8
    @Published public var vanishingPoints: [CGPoint] = [
        CGPoint(x: 500, y: 900),
        CGPoint(x: 2200, y: 900),
        CGPoint(x: 1350, y: 200)
    ]

    private var assistAnchor: SIMD2<Float>?
    private var assistAxisAngle: Float?

    public init() {}

    public func beginAssistedStroke(at point: SIMD2<Float>) {
        assistAnchor = point
        assistAxisAngle = nil
    }

    /// Snaps stroke points to guide geometry when Drawing Assist is enabled.
    public func projectAssistedPoint(_ point: SIMD2<Float>, canvasSize: CGSize) -> SIMD2<Float> {
        guard isAssistedDrawingEnabled else { return point }
        switch guideType {
        case .grid2D:
            guard let anchor = assistAnchor else { return point }
            let dx = abs(point.x - anchor.x)
            let dy = abs(point.y - anchor.y)
            return dx >= dy ? SIMD2<Float>(point.x, anchor.y) : SIMD2<Float>(anchor.x, point.y)
        case .isometric:
            guard let anchor = assistAnchor else { return point }
            let delta = point - anchor
            let angles: [Float] = [.pi / 6, .pi / 2, 5 * .pi / 6, -.pi / 6, -.pi / 2, -5 * .pi / 6]
            let rawAngle = atan2(delta.y, delta.x)
            let snapped = angles.min(by: { abs($0 - rawAngle) < abs($1 - rawAngle) }) ?? 0
            let len = simd_length(delta)
            return anchor + SIMD2<Float>(cos(snapped) * len, sin(snapped) * len)
        case .perspective1Pt, .perspective2Pt, .perspective3Pt:
            guard let anchor = assistAnchor, !vanishingPoints.isEmpty else { return point }
            if assistAxisAngle == nil && simd_distance(anchor, point) > 12 {
                // Lock to nearest vanishing point ray or horizontal/vertical horizon
                let delta = point - anchor
                var candidates: [Float] = [0, .pi / 2]
                for vp in vanishingPoints {
                    let vpVec = SIMD2<Float>(Float(vp.x), Float(vp.y)) - anchor
                    candidates.append(atan2(vpVec.y, vpVec.x))
                }
                let rawAngle = atan2(delta.y, delta.x)
                assistAxisAngle = candidates.min(by: {
                    let a = abs(atan2(sin($0 - rawAngle), cos($0 - rawAngle)))
                    let b = abs(atan2(sin($1 - rawAngle), cos($1 - rawAngle)))
                    return min(a, .pi - a) < min(b, .pi - b)
                })
            }
            if let angle = assistAxisAngle {
                let dir = SIMD2<Float>(cos(angle), sin(angle))
                let proj = simd_dot(point - anchor, dir)
                return anchor + dir * proj
            }
            return point
        default:
            return point
        }
    }

    /// Replicates a BrushDab across active symmetry axes (Vertical, Horizontal, Quadrant, Radial).
    public func replicateSymmetryDabs(_ dabs: [BrushDab], canvasSize: CGSize) -> [BrushDab] {
        let cx = Float(canvasSize.width) * 0.5
        let cy = Float(canvasSize.height) * 0.5
        var out = dabs

        switch guideType {
        case .symmetryVertical:
            for d in dabs {
                out.append(mirroredDab(d, center: SIMD2<Float>(2 * cx - d.center.x, d.center.y), rot: .pi - d.rotationRad))
            }
        case .symmetryHorizontal:
            for d in dabs {
                out.append(mirroredDab(d, center: SIMD2<Float>(d.center.x, 2 * cy - d.center.y), rot: -d.rotationRad))
            }
        case .symmetryQuadrant:
            for d in dabs {
                out.append(mirroredDab(d, center: SIMD2<Float>(2 * cx - d.center.x, d.center.y), rot: .pi - d.rotationRad))
                out.append(mirroredDab(d, center: SIMD2<Float>(d.center.x, 2 * cy - d.center.y), rot: -d.rotationRad))
                out.append(mirroredDab(d, center: SIMD2<Float>(2 * cx - d.center.x, 2 * cy - d.center.y), rot: d.rotationRad + .pi))
            }
        case .symmetryRadial:
            let count = max(2, radialSegments)
            let step = (2.0 * Float.pi) / Float(count)
            for k in 1..<count {
                let theta = step * Float(k)
                let cs = cos(theta)
                let sn = sin(theta)
                for d in dabs {
                    let rel = d.center - SIMD2<Float>(cx, cy)
                    let rotated = SIMD2<Float>(rel.x * cs - rel.y * sn, rel.x * sn + rel.y * cs) + SIMD2<Float>(cx, cy)
                    out.append(mirroredDab(d, center: rotated, rot: d.rotationRad + theta))
                }
            }
        default:
            break
        }
        return out
    }

    private func mirroredDab(_ d: BrushDab, center: SIMD2<Float>, rot: Float) -> BrushDab {
        BrushDab(
            center: center,
            radiusPx: d.radiusPx,
            rotationRad: rot,
            color: d.color,
            flow: d.flow,
            hardness: d.hardness,
            grainScale: d.grainScale,
            grainDepth: d.grainDepth,
            shapeKind: d.shapeKind,
            smudgeDelta: d.smudgeDelta,
            wetDilution: d.wetDilution,
            wetCharge: d.wetCharge
        )
    }
}

// MARK: - QuickShape Geometry Recognition

public enum RecognizedQuickShape: Equatable, Sendable {
    case line(start: SIMD2<Float>, end: SIMD2<Float>)
    case circle(center: SIMD2<Float>, radius: Float)
    case ellipse(center: SIMD2<Float>, rx: Float, ry: Float)
    case rectangle(minPt: SIMD2<Float>, maxPt: SIMD2<Float>)
    case triangle(p1: SIMD2<Float>, p2: SIMD2<Float>, p3: SIMD2<Float>)
}

public enum QuickShapeRecognizer {
    /// Analyzes a raw stroke polyline and detects clean geometric primitives (Line, Circle, Ellipse, Triangle, Rectangle).
    public static func recognize(from points: [SIMD2<Float>]) -> RecognizedQuickShape? {
        guard points.count >= 6 else { return nil }
        let first = points[0]
        let last = points[points.count - 1]

        // Compute bounding box & total path length
        var minP = first, maxP = first
        var pathLen: Float = 0
        for i in 1..<points.count {
            minP = simd_min(minP, points[i])
            maxP = simd_max(maxP, points[i])
            pathLen += simd_distance(points[i - 1], points[i])
        }

        let chord = simd_distance(first, last)
        let diag = simd_distance(minP, maxP)
        guard diag > 20 else { return nil }

        // 1. Straight line check: path length closely matches endpoint chord
        if chord > diag * 0.80 && pathLen < chord * 1.15 {
            return .line(start: first, end: last)
        }

        // Closed shape check
        let isClosed = chord < diag * 0.35
        guard isClosed else { return nil }

        let center = (minP + maxP) * 0.5
        let rx = (maxP.x - minP.x) * 0.5
        let ry = (maxP.y - minP.y) * 0.5

        // Evaluate normalized radial variance for Circle / Ellipse vs Polygon
        let avgR = (rx + ry) * 0.5
        var circleErrorSum: Float = 0
        var ellipseErrorSum: Float = 0
        for p in points {
            let d = simd_distance(p, center)
            circleErrorSum += abs(d - avgR) / max(1, avgR)
            let ex = (p.x - center.x) / max(1, rx)
            let ey = (p.y - center.y) / max(1, ry)
            ellipseErrorSum += abs(sqrt(ex * ex + ey * ey) - 1.0)
        }
        let meanCircleErr = circleErrorSum / Float(points.count)
        let meanEllipseErr = ellipseErrorSum / Float(points.count)

        if meanCircleErr < 0.14 && abs(rx - ry) / max(rx, ry) < 0.18 {
            return .circle(center: center, radius: avgR)
        }
        if meanEllipseErr < 0.16 {
            return .ellipse(center: center, rx: rx, ry: ry)
        }

        // Check rectangular vs triangular bounds
        var cornerCount = 0
        let step = max(1, points.count / 12)
        for i in stride(from: step, to: points.count - step, by: step) {
            let v1 = simd_normalize(points[i] - points[i - step])
            let v2 = simd_normalize(points[i + step] - points[i])
            if simd_dot(v1, v2) < 0.55 { cornerCount += 1 }
        }
        if cornerCount <= 3 {
            return .triangle(
                p1: SIMD2<Float>(center.x, minP.y),
                p2: SIMD2<Float>(maxP.x, maxP.y),
                p3: SIMD2<Float>(minP.x, maxP.y)
            )
        }
        return .rectangle(minPt: minP, maxPt: maxP)
    }

    /// Generates evenly-spaced polyline points for rendering a recognized QuickShape with the active brush.
    public static func samplePoints(for shape: RecognizedQuickShape, segments: Int = 96) -> [SIMD2<Float>] {
        switch shape {
        case let .line(start, end):
            return (0...segments).map { i in
                let t = Float(i) / Float(segments)
                return start + (end - start) * t
            }
        case let .circle(center, radius):
            return (0...segments).map { i in
                let a = (Float(i) / Float(segments)) * 2 * .pi
                return center + SIMD2<Float>(cos(a) * radius, sin(a) * radius)
            }
        case let .ellipse(center, rx, ry):
            return (0...segments).map { i in
                let a = (Float(i) / Float(segments)) * 2 * .pi
                return center + SIMD2<Float>(cos(a) * rx, sin(a) * ry)
            }
        case let .rectangle(minPt, maxPt):
            let corners = [
                minPt,
                SIMD2<Float>(maxPt.x, minPt.y),
                maxPt,
                SIMD2<Float>(minPt.x, maxPt.y),
                minPt
            ]
            return subdividePolygon(corners, stepsPerEdge: max(8, segments / 4))
        case let .triangle(p1, p2, p3):
            return subdividePolygon([p1, p2, p3, p1], stepsPerEdge: max(10, segments / 3))
        }
    }

    private static func subdividePolygon(_ vertices: [SIMD2<Float>], stepsPerEdge: Int) -> [SIMD2<Float>] {
        var pts: [SIMD2<Float>] = []
        for idx in 0..<(vertices.count - 1) {
            let a = vertices[idx]
            let b = vertices[idx + 1]
            for s in 0..<stepsPerEdge {
                let t = Float(s) / Float(stepsPerEdge)
                pts.append(a + (b - a) * t)
            }
        }
        if let last = vertices.last { pts.append(last) }
        return pts
    }
}
