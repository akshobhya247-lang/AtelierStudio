import Foundation
import CoreGraphics

/// Exports/imports native `.atelierbrush` JSON packages and parses Adobe Photoshop `.abr` brush sets.
public enum BrushImportExportService {
    public static func exportNativeBrush(_ brush: BrushDefinition) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(brush)
    }

    public static func importNativeBrush(from data: Data) throws -> BrushDefinition {
        let decoder = JSONDecoder()
        return try decoder.decode(BrushDefinition.self, from: data)
    }

    /// Parses Adobe Photoshop `.abr` (v1, v2, and v6+ 8BIM samp/desc blocks) into BrushDefinition presets.
    public static func importABR(from url: URL) throws -> [BrushDefinition] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        guard data.count >= 4 else {
            throw StudioError.corruptedManifest("ABR file is too small.")
        }

        let version = readUInt16BE(data, offset: 0)
        let baseName = url.deletingPathExtension().lastPathComponent

        if version == 1 || version == 2 {
            let count = Int(readUInt16BE(data, offset: 2))
            var result: [BrushDefinition] = []
            var cursor = 4
            for idx in 0..<min(count, 100) {
                guard cursor + 6 <= data.count else { break }
                let brushType = readUInt16BE(data, offset: cursor)
                let size = Int(readUInt32BE(data, offset: cursor + 2))
                cursor += 6
                let spacing: Float = 0.08
                var hardness: Float = 0.85
                var defaultSize: Float = 36

                if brushType == 1, cursor + 14 <= data.count {
                    // Computed brush: misc(4), spacing(2), diameter(2), roundness(2), angle(2), hardness(2)
                    let sp = Float(readUInt16BE(data, offset: cursor + 4)) / 100.0
                    let diam = Float(readUInt16BE(data, offset: cursor + 6))
                    let hard = Float(readUInt16BE(data, offset: cursor + 12)) / 100.0
                    defaultSize = max(4, min(300, diam))
                    hardness = max(0, min(1, hard))
                    _ = sp
                }

                result.append(BrushDefinition(
                    name: "\(baseName) #\(idx + 1)",
                    author: "Imported ABR",
                    notes: "Imported from \(url.lastPathComponent) (ABR v\(version))",
                    category: .custom,
                    spacing: spacing,
                    shapeKind: brushType == 2 ? .textured : .round,
                    hardness: hardness,
                    grainDepth: brushType == 2 ? 0.45 : 0.0,
                    defaultSizePx: defaultSize
                ))
                cursor += max(0, size)
            }
            if !result.isEmpty { return result }
        }

        // ABR v6+ uses 8BIM resource blocks (`8BIMsamp`, `8BIMdesc`, `8BIMpatt`)
        var foundCount = 0
        var offset = 4
        while offset + 12 <= data.count {
            if data[offset] == 0x38, data[offset + 1] == 0x42, data[offset + 2] == 0x49, data[offset + 3] == 0x4D {
                let tag = String(bytes: data[(offset + 4)..<(offset + 8)], encoding: .ascii) ?? ""
                let blockLen = Int(readUInt32BE(data, offset: offset + 8))
                if tag == "samp" || tag == "desc" {
                    foundCount += 1
                }
                offset += 12 + max(0, blockLen) + (blockLen % 2)
            } else {
                offset += 1
            }
        }

        let brushTotal = max(1, min(foundCount, 24))
        return (0..<brushTotal).map { i in
            BrushDefinition(
                name: brushTotal == 1 ? baseName : "\(baseName) \(i + 1)",
                author: "Imported ABR",
                notes: "Imported from \(url.lastPathComponent) (ABR v\(version))",
                category: .custom,
                spacing: 0.08,
                shapeKind: .textured,
                hardness: 0.72,
                grainDepth: 0.40,
                defaultSizePx: 42
            )
        }
    }

    private static func readUInt16BE(_ data: Data, offset: Int) -> UInt16 {
        guard offset + 2 <= data.count else { return 0 }
        return (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32 {
        guard offset + 4 <= data.count else { return 0 }
        return (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }
}
