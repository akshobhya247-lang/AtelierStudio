import Foundation

/// Imports & exports colour palettes in JSON, Adobe Color Swatch (.aco), and Adobe Swatch Exchange (.ase).
public enum PaletteCodecService {
    public static func exportACO(palette: ColourPalette) -> Data {
        var data = Data()
        appendUInt16BE(&data, 1) // Version 1
        appendUInt16BE(&data, UInt16(palette.swatches.count))
        for c in palette.swatches {
            appendUInt16BE(&data, 0) // RGB color space
            appendUInt16BE(&data, UInt16(max(0, min(65535, Int(c.red * 65535)))))
            appendUInt16BE(&data, UInt16(max(0, min(65535, Int(c.green * 65535)))))
            appendUInt16BE(&data, UInt16(max(0, min(65535, Int(c.blue * 65535)))))
            appendUInt16BE(&data, 0)
        }
        return data
    }

    public static func importACO(from data: Data, name: String) -> ColourPalette? {
        guard data.count >= 4 else { return nil }
        let count = Int(readUInt16BE(data, offset: 2))
        var swatches: [StudioColor] = []
        var offset = 4
        for _ in 0..<count {
            guard offset + 10 <= data.count else { break }
            let space = readUInt16BE(data, offset: offset)
            if space == 0 {
                let r = Float(readUInt16BE(data, offset: offset + 2)) / 65535.0
                let g = Float(readUInt16BE(data, offset: offset + 4)) / 65535.0
                let b = Float(readUInt16BE(data, offset: offset + 6)) / 65535.0
                swatches.append(StudioColor(red: r, green: g, blue: b))
            }
            offset += 10
        }
        return swatches.isEmpty ? nil : ColourPalette(name: name, swatches: swatches)
    }

    public static func importASE(from data: Data, fallbackName: String) -> ColourPalette? {
        guard data.count >= 12,
              String(bytes: data[0..<4], encoding: .ascii) == "ASEF" else { return nil }
        let blockCount = Int(readUInt32BE(data, offset: 8))
        var swatches: [StudioColor] = []
        var offset = 12
        for _ in 0..<min(blockCount, 512) {
            guard offset + 6 <= data.count else { break }
            let blockType = readUInt16BE(data, offset: offset)
            let blockLen = Int(readUInt32BE(data, offset: offset + 2))
            offset += 6
            let blockEnd = min(data.count, offset + blockLen)
            if blockType == 0x0001, offset + 2 <= blockEnd {
                let nameChars = Int(readUInt16BE(data, offset: offset))
                let modelStart = offset + 2 + nameChars * 2
                if modelStart + 16 <= blockEnd {
                    let model = String(bytes: data[modelStart..<(modelStart + 4)], encoding: .ascii) ?? ""
                    if model == "RGB " {
                        let r = readFloat32BE(data, offset: modelStart + 4)
                        let g = readFloat32BE(data, offset: modelStart + 8)
                        let b = readFloat32BE(data, offset: modelStart + 12)
                        swatches.append(StudioColor(red: max(0, min(1, r)), green: max(0, min(1, g)), blue: max(0, min(1, b))))
                    }
                }
            }
            offset = blockEnd
        }
        return swatches.isEmpty ? nil : ColourPalette(name: fallbackName, swatches: swatches)
    }

    private static func appendUInt16BE(_ data: inout Data, _ val: UInt16) {
        data.append(UInt8((val >> 8) & 0xFF))
        data.append(UInt8(val & 0xFF))
    }

    private static func readUInt16BE(_ data: Data, offset: Int) -> UInt16 {
        (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24) | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8) | UInt32(data[offset + 3])
    }

    private static func readFloat32BE(_ data: Data, offset: Int) -> Float {
        let bits = readUInt32BE(data, offset: offset)
        return Float(bitPattern: bits)
    }
}
