import Foundation

/// CloudKit asset upload/delivery handler
struct CloudKitHandler {

    struct Config {
        let containerID: String
        let apiToken: String
        let environment: String = "production"
    }

    struct UploadRequest: Codable {
        let fileName: String
        let containerID: String
        let fileSize: Int64
    }

    struct UploadResponse: Codable {
        let recordID: String
        let assetURL: String
        let expiresAt: String
        let status: String
    }

    static func handleUpload(
        fileData: Data,
        fileName: String,
        config: Config
    ) async throws -> UploadResponse {

        // Validate file
        guard fileData.count > 0 else {
            throw CloudKitError.emptyFile
        }

        guard fileName.hasSuffix(".mlpackage") ||
              fileName.hasSuffix(".safetensors") ||
              fileName.hasSuffix(".gguf") else {
            throw CloudKitError.unsupportedFormat
        }

        // Create record ID (model name + timestamp)
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let recordID = "\(fileName)_\(timestamp)"

        // Simulate CloudKit upload (would call actual CloudKit API)
        let assetURL = "/assets/\(recordID)"

        // Save locally for now
        let modelDir = AppleIPaths.cacheDir.appendingPathComponent("cloudkit")
        try FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        let localPath = modelDir.appendingPathComponent(fileName)
        try fileData.write(to: localPath)

        // Register in ModelManager
        let familyName = parseFamily(from: fileName)
        ModelManager.register(
            name: recordID,
            path: localPath.path,
            family: familyName,
            parameterSize: "unknown",
            quantization: "unknown"
        )

        return UploadResponse(
            recordID: recordID,
            assetURL: assetURL,
            expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(86400 * 30)),
            status: "success"
        )
    }

    static func handleDownload(
        recordID: String,
        config: Config
    ) async throws -> Data {

        // Look up asset in local cache
        let modelDir = AppleIPaths.cacheDir.appendingPathComponent("cloudkit")
        let assetPath = modelDir.appendingPathComponent(recordID)

        guard FileManager.default.fileExists(atPath: assetPath.path) else {
            throw CloudKitError.assetNotFound
        }

        return try Data(contentsOf: assetPath)
    }

    private static func parseFamily(from fileName: String) -> String {
        let lower = fileName.lowercased()
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("llama") { return "llama" }
        if lower.contains("glm") { return "glm" }
        return "unknown"
    }
}

enum CloudKitError: Error, LocalizedError {
    case emptyFile
    case unsupportedFormat
    case assetNotFound
    case uploadFailed(String)
    case invalidToken

    var errorDescription: String? {
        switch self {
        case .emptyFile: return "File is empty"
        case .unsupportedFormat: return "Unsupported file format (use .mlpackage, .safetensors, .gguf)"
        case .assetNotFound: return "Asset not found in CloudKit"
        case .uploadFailed(let msg): return "Upload failed: \(msg)"
        case .invalidToken: return "Invalid CloudKit API token"
        }
    }
}
