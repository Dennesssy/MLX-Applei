import Foundation
import CloudKit

// MARK: - Core imports (same target, required for compilation)
// Paths, logging, and model registration are in Core/ directory
// These are explicitly imported for type resolution in this server handler

actor CloudKitHandler {
    static let shared = CloudKitHandler()

    private let container = CKContainer.default()
    private lazy var database: CKDatabase = container.privateCloudDatabase

    struct Config: Codable, Sendable {
        let containerID: String
        let apiToken: String
        let keychainService: String
    }

    struct ModelRecord: Identifiable {
        let id: String
        let name: String
        let modelType: String
        let fileAsset: CKAsset?
        let metadata: String
        let createdDate: Date
        let updatedDate: Date
    }

    nonisolated private static func parseFamily(from fileName: String) -> String {
        let lower = fileName.lowercased()
        if lower.contains("bge") || lower.contains("embed") { return "embedding" }
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("llama") { return "llama" }
        if lower.contains("glm") { return "glm" }
        if lower.contains("bert") { return "bert" }
        return "unknown"
    }

    nonisolated private static func parseModelType(from fileName: String) -> String {
        if fileName.hasSuffix(".mlpackage") { return "coreml" }
        if fileName.hasSuffix(".safetensors") { return "mlx" }
        if fileName.hasSuffix(".gguf") { return "gguf" }
        return "unknown"
    }

    /// Upload model file to CloudKit and register in ModelManager
    func uploadModel(
        fileURL: URL,
        modelName: String,
        metadata: [String: Any] = [:]
    ) async throws -> ModelRecord {
        let fileName = fileURL.lastPathComponent

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw CloudKitError.fileNotFound
        }

        let asset = CKAsset(fileURL: fileURL)

        let recordID = CKRecord.ID(recordName: UUID().uuidString)
        let record = CKRecord(recordType: "ModelAsset", recordID: recordID)

        let family = Self.parseFamily(from: fileName)
        let modelType = Self.parseModelType(from: fileName)

        record["name"] = modelName
        record["family"] = family
        record["modelType"] = modelType
        record["fileName"] = fileName
        record["fileAsset"] = asset
        record["metadata"] = (try? JSONSerialization.data(withJSONObject: metadata)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        record["createdDate"] = Date()
        record["updatedDate"] = Date()

        let savedRecord = try await database.save(record)

        // Register in ModelManager
        let destPath = AppleIPaths.modelDir(for: modelName).path
        try FileManager.default.createDirectory(atPath: destPath, withIntermediateDirectories: true)
        let destURL = URL(fileURLWithPath: destPath)

        // Copy file to local registry
        try FileManager.default.copyItem(at: fileURL, to: destURL.appendingPathComponent(fileName))

        ModelManager.register(
            name: modelName,
            path: destPath,
            family: family,
            parameterSize: metadata["paramSize"] as? String ?? "unknown",
            quantization: metadata["quantization"] as? String ?? "unknown",
            backend: modelType == "coreml" ? "coreml" : "mlx"
        )

        alog("✓ Registered model '\(modelName)' from CloudKit")

        return ModelRecord(
            id: savedRecord.recordID.recordName,
            name: modelName,
            modelType: modelType,
            fileAsset: asset,
            metadata: record["metadata"] as? String ?? "{}",
            createdDate: savedRecord.creationDate ?? Date(),
            updatedDate: savedRecord.modificationDate ?? Date()
        )
    }

    /// Download model from CloudKit by record ID
    func downloadModel(
        recordID: String,
        to destination: URL
    ) async throws -> URL {
        let ckRecordID = CKRecord.ID(recordName: recordID)
        let record = try await database.record(for: ckRecordID)

        guard let asset = record["fileAsset"] as? CKAsset else {
            throw CloudKitError.assetNotFound
        }

        guard let sourceURL = asset.fileURL else {
            throw CloudKitError.assetURLNotFound
        }

        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let fileName = record["fileName"] as? String ?? "model"
        let destURL = destination.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: sourceURL, to: destURL)

        return destURL
    }

    /// Fetch all available models from CloudKit
    func fetchModels() async throws -> [ModelRecord] {
        let query = CKQuery(recordType: "ModelAsset", predicate: NSPredicate(value: true))
        let results = try await database.records(matching: query)

        return results.matchResults.compactMap { _, result in
            switch result {
            case .success(let record):
                return ModelRecord(
                    id: record.recordID.recordName,
                    name: record["name"] as? String ?? "Unknown",
                    modelType: record["modelType"] as? String ?? "unknown",
                    fileAsset: record["fileAsset"] as? CKAsset,
                    metadata: record["metadata"] as? String ?? "{}",
                    createdDate: record.creationDate ?? Date(),
                    updatedDate: record.modificationDate ?? Date()
                )
            case .failure:
                return nil
            }
        }
    }

    /// Delete model record from CloudKit
    func deleteModel(recordID: String) async throws {
        let ckRecordID = CKRecord.ID(recordName: recordID)
        _ = try await database.deleteRecord(withID: ckRecordID)
    }
}

enum CloudKitError: Error, LocalizedError {
    case fileNotFound
    case unsupportedFormat
    case assetCreationFailed
    case assetNotFound
    case assetURLNotFound
    case uploadFailed(String)
    case downloadFailed(String)
    case recordNotFound

    var errorDescription: String? {
        switch self {
        case .fileNotFound: return "File not found"
        case .unsupportedFormat: return "Unsupported file format (use .mlpackage, .safetensors, .gguf)"
        case .assetCreationFailed: return "Failed to create CloudKit asset"
        case .assetNotFound: return "Asset not found in CloudKit record"
        case .assetURLNotFound: return "Asset URL not accessible"
        case .uploadFailed(let msg): return "Upload failed: \(msg)"
        case .downloadFailed(let msg): return "Download failed: \(msg)"
        case .recordNotFound: return "Record not found in CloudKit"
        }
    }
}
