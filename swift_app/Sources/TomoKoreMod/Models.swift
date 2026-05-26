import AppKit
import Foundation
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case convert = "Convert"
    case library = "Library"
    case settings = "Settings"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .convert: return "arrow.triangle.2.circlepath"
        case .library: return "photo.on.rectangle"
        case .settings: return "gearshape"
        }
    }
}

func detectFileType(_ url: URL) -> FileType {
    let name = url.lastPathComponent.lowercased()
    if name.hasSuffix(".canvas.zs") { return .canvasZs }
    if name.hasSuffix(".ugctex.zs") { return .ugcTexZs }
    if name.hasSuffix(".canvas") { return .canvasRaw }
    if name.hasSuffix(".ugctex") { return .ugcTexRaw }
    if name.hasSuffix(".png") { return .imagePNG }
    if name.hasSuffix(".jpg") || name.hasSuffix(".jpeg") { return .imageJPEG }
    if name.hasSuffix(".webp") { return .imageWEBP }
    if name.hasSuffix(".bmp") { return .imageBMP }
    if name.hasSuffix(".tif") || name.hasSuffix(".tiff") { return .imageTIFF }
    return .unsupported
}

enum ConversionMode: String, CaseIterable, Identifiable {
    case textureToPng = "Texture/Canvas to Image"
    case imageToRawPair = "Image to Uncompressed Texture/Canvas"
    case imageToCompressedPair = "Image to Compressed Texture/Canvas"

    var id: String { rawValue }

    var pythonMode: String {
        switch self {
        case .textureToPng: return "texture_to_png"
        case .imageToRawPair: return "png_to_raw_pair"
        case .imageToCompressedPair: return "png_to_compressed_pair"
        }
    }

    static func fromPythonMode(_ value: String) -> ConversionMode {
        switch value {
        case "texture_to_png": return .textureToPng
        case "png_to_raw_pair": return .imageToRawPair
        case "png_to_compressed_pair": return .imageToCompressedPair
        default: return .imageToCompressedPair
        }
    }
}

enum FileType: String {
    case imagePNG = "image_png"
    case imageJPEG = "image_jpeg"
    case imageWEBP = "image_webp"
    case imageBMP = "image_bmp"
    case imageTIFF = "image_tiff"
    case canvasRaw = "canvas_raw"
    case canvasZs = "canvas_zs"
    case ugcTexRaw = "ugctex_raw"
    case ugcTexZs = "ugctex_zs"
    case unsupported

    var displayName: String {
        switch self {
        case .imagePNG: return "PNG"
        case .imageJPEG: return "JPEG"
        case .imageWEBP: return "WEBP"
        case .imageBMP: return "BMP"
        case .imageTIFF: return "TIFF"
        case .canvasRaw: return "Canvas Raw"
        case .canvasZs: return "Canvas ZS"
        case .ugcTexRaw: return "UgcTex Raw"
        case .ugcTexZs: return "UgcTex ZS"
        case .unsupported: return "Unsupported"
        }
    }

    var isImage: Bool {
        switch self {
        case .imagePNG, .imageJPEG, .imageWEBP, .imageBMP, .imageTIFF: return true
        default: return false
        }
    }

    var isTexture: Bool {
        switch self {
        case .canvasRaw, .canvasZs, .ugcTexRaw, .ugcTexZs: return true
        default: return false
        }
    }

    static func fromBackend(_ value: String) -> FileType {
        FileType(rawValue: value) ?? .unsupported
    }
}

enum QueueStatus: String, Codable {
    case queued = "Queued"
    case running = "Running"
    case success = "Success"
    case failed = "Failed"
    case skipped = "Skipped"
}

struct QueuedFile: Identifiable, Hashable {
    let id: UUID
    let url: URL
    var isSelected: Bool
    var fileType: FileType
    var status: QueueStatus
    var outputPath: String?
    var error: String?

    init(url: URL, fileType: FileType = .unsupported, isSelected: Bool = true, status: QueueStatus = .queued, outputPath: String? = nil, error: String? = nil) {
        self.id = UUID()
        self.url = url
        self.fileType = fileType
        self.isSelected = isSelected
        self.status = status
        self.outputPath = outputPath
        self.error = error
    }
}

struct PythonConversionResult: Codable, Identifiable {
    var id: String { input + (output ?? "") + (mode) }
    let ok: Bool
    let input: String
    let output: String?
    let mode: String
    let message: String?
    let error: String?
    let file_type: String?
    let skipped: Bool?
}

struct PythonConversionBatchResult: Codable {
    let ok: Bool
    let mode: String?
    let input: String?
    let outputs: [PythonConversionResult]?
    let succeeded: Int?
    let failed: Int?
    let skipped: Int?
}

struct LibraryItem: Codable, Identifiable, Hashable {
    let id: String
    let originalPath: String
    let libraryPath: String
    let createdAt: String
    let fileType: String
    let width: Int?
    let height: Int?
    let sizeBytes: Int?
    let lastOutputPath: String?
    let notes: String

    enum CodingKeys: String, CodingKey {
        case id
        case originalPath = "original_path"
        case libraryPath = "library_path"
        case createdAt = "created_at"
        case fileType = "file_type"
        case width
        case height
        case sizeBytes = "size_bytes"
        case lastOutputPath = "last_output_path"
        case notes
    }
}

struct LibraryListResponse: Codable {
    let ok: Bool
    let items: [LibraryItem]
}

struct LibraryActionResponse: Codable {
    let ok: Bool
    let item: LibraryItem?
    let id: String?
    let message: String?
    let error: String?
}

struct SelfTestResponse: Codable {
    let ok: Bool
    let checks: [String: AnyCodable]?
    let error: String?
}

struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self.value = value; return }
        if let value = try? container.decode(Int.self) { self.value = value; return }
        if let value = try? container.decode(Double.self) { self.value = value; return }
        if let value = try? container.decode(String.self) { self.value = value; return }
        if let value = try? container.decode([String: AnyCodable].self) { self.value = value; return }
        if let value = try? container.decode([AnyCodable].self) { self.value = value; return }
        self.value = NSNull()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let value as Bool: try container.encode(value)
        case let value as Int: try container.encode(value)
        case let value as Double: try container.encode(value)
        case let value as String: try container.encode(value)
        case let value as [String: AnyCodable]: try container.encode(value)
        case let value as [AnyCodable]: try container.encode(value)
        default: try container.encodeNil()
        }
    }
}

enum AppLog {
    static var logURL: URL { PythonBridge.shared.logFileURL }

    static func append(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        try? FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: logURL, atomically: true, encoding: .utf8)
        }
    }

    static func read() -> String {
        (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
    }

    static func clear() {
        try? "".write(to: logURL, atomically: true, encoding: .utf8)
    }

    static func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([logURL])
    }
}

enum LaunchLog {
    static var logURL: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("TomoKoreMod", isDirectory: true)
            .appendingPathComponent("launch.log")
    }

    static func append(_ message: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"
        try? FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: logURL, atomically: true, encoding: .utf8)
        }
    }

    static func recordLaunchStart() {
        let bridge = PythonBridge.shared
        let backendCandidate = PythonBridge.bundledBackendCandidateURL()
        append("app launch timestamp: \(ISO8601DateFormatter().string(from: Date()))")
        append("Bundle.main.bundlePath: \(Bundle.main.bundlePath)")
        append("Bundle.main.resourcePath: \(Bundle.main.resourcePath ?? "<nil>")")
        append("backend path: \(backendCandidate?.path ?? "<nil>") exists=\(backendCandidate.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)")
        append("executable path: \(Bundle.main.executableURL?.path ?? "<nil>")")
        append("user data dir: \(bridge.userDataDirectory.path)")
        append("selected python path: \(bridge.currentPythonURL?.path ?? "<none>")")
    }

    static func readTail(maxLines: Int = 100) -> String {
        let text = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(maxLines).joined(separator: "\n")
    }
}

extension URL {
    var isSupportedFacepaintInput: Bool {
        detectFileType(self) != .unsupported
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([self])
    }
}