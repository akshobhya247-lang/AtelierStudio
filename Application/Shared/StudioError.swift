import Foundation

public enum StudioError: LocalizedError, Sendable {
    case invalidCanvasDimensions(width: Int, height: Int)
    case documentNotFound(URL)
    case corruptedManifest(String)
    case unsupportedFormatVersion(Int)
    case tileSerializationFailed(String)
    case tileDeserializationFailed(String)
    case layerNotFound(UUID)
    case layerLocked(String)
    case metalDeviceUnavailable
    case metalPipelineBuildFailed(String)
    case diskWriteFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidCanvasDimensions(w, h):
            return "Canvas dimensions \(w)x\(h) exceed device limits or are invalid."
        case let .documentNotFound(url):
            return "Artwork document not found at \(url.lastPathComponent)."
        case let .corruptedManifest(detail):
            return "Document manifest could not be read: \(detail)"
        case let .unsupportedFormatVersion(version):
            return "Document format version \(version) is newer than this version of AtelierStudio."
        case let .tileSerializationFailed(reason):
            return "Failed to serialize canvas tile: \(reason)"
        case let .tileDeserializationFailed(reason):
            return "Failed to decode canvas tile: \(reason)"
        case let .layerNotFound(id):
            return "Layer \(id.uuidString) does not exist in document."
        case let .layerLocked(name):
            return "Layer '\(name)' is locked and cannot be edited."
        case .metalDeviceUnavailable:
            return "Metal GPU device is unavailable on this hardware."
        case let .metalPipelineBuildFailed(name):
            return "Failed to compile Metal pipeline state: \(name)"
        case let .diskWriteFailed(reason):
            return "Failed to save artwork safely: \(reason)"
        }
    }
}
