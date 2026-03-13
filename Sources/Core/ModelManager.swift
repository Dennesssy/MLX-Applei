import Foundation

/// Persistent model registry backed by ~/.applei/models.json
struct ModelManager {

    // MARK: - Registry entry stored on disk

    struct ModelEntry: Codable {
        var name: String
        var path: String
        var format: String
        var family: String
        var parameterSize: String
        var quantizationLevel: String
        var size: Int64
        var digest: String
        var modifiedAt: String

        enum CodingKeys: String, CodingKey {
            case name, path, format, family
            case parameterSize = "parameter_size"
            case quantizationLevel = "quantization_level"
            case size, digest
            case modifiedAt = "modified_at"
        }
    }

    // MARK: - Built-in defaults (seeded on first launch)

    private static let builtinModels: [ModelEntry] = [
        ModelEntry(
            name: "glm-flash",
            path: "/Users/denn/ML/glm-4.7-flash-4bit",
            format: "safetensors",
            family: "glm4",
            parameterSize: "7B",
            quantizationLevel: "4bit",
            size: 0,
            digest: "",
            modifiedAt: ""
        ),
        ModelEntry(
            name: "llama",
            path: "/Users/denn/ML/llama-3.2-1b-4bit",
            format: "safetensors",
            family: "llama",
            parameterSize: "1B",
            quantizationLevel: "4bit",
            size: 0,
            digest: "",
            modifiedAt: ""
        ),
        ModelEntry(
            name: "qwen3.5-0.6b",
            path: "\(AppleIPaths.modelsDir.path)/qwen3.5-0.6b",
            format: "mlx",
            family: "qwen3",
            parameterSize: "0.6B",
            quantizationLevel: "4bit",
            size: 88000000,
            digest: "",
            modifiedAt: ""
        ),
    ]

    // MARK: - Public API

    /// Load the registry from disk, seeding defaults if empty
    static func loadRegistry() -> [ModelEntry] {
        let url = AppleIPaths.modelsJSON
        if let data = try? Data(contentsOf: url),
           let entries = try? JSONDecoder().decode([ModelEntry].self, from: data),
           !entries.isEmpty {
            return entries
        }
        // Seed with builtins and persist
        var entries = builtinModels
        for i in entries.indices {
            entries[i] = enrichEntry(entries[i])
        }
        saveRegistry(entries)
        return entries
    }

    /// Save the registry to disk
    static func saveRegistry(_ entries: [ModelEntry]) {
        let url = AppleIPaths.modelsJSON
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(entries) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Resolve a model name to its full path
    static func resolvePath(for modelName: String) -> String? {
        let registry = loadRegistry()
        if let entry = registry.first(where: { $0.name == modelName }) {
            if FileManager.default.fileExists(atPath: entry.path) {
                return entry.path
            }
        }
        // Check if it's already a full path
        if FileManager.default.fileExists(atPath: modelName) {
            return modelName
        }
        return nil
    }

    /// Get all available model names
    static func availableModels() -> [String] {
        loadRegistry().map { $0.name }
    }

    /// Get full model info
    static func modelInfo(for name: String) -> ModelEntry? {
        loadRegistry().first(where: { $0.name == name })
    }

    /// Register a new model or update an existing one
    static func register(name: String, path: String, family: String = "unknown",
                         parameterSize: String = "unknown", quantization: String = "unknown") {
        var registry = loadRegistry()
        var entry = ModelEntry(
            name: name,
            path: path,
            format: "safetensors",
            family: family,
            parameterSize: parameterSize,
            quantizationLevel: quantization,
            size: 0,
            digest: "",
            modifiedAt: ""
        )
        entry = enrichEntry(entry)

        if let idx = registry.firstIndex(where: { $0.name == name }) {
            registry[idx] = entry
        } else {
            registry.append(entry)
        }
        saveRegistry(registry)
    }

    /// Remove a model from the registry
    @discardableResult
    static func remove(name: String) -> Bool {
        var registry = loadRegistry()
        let before = registry.count
        registry.removeAll(where: { $0.name == name })
        if registry.count < before {
            saveRegistry(registry)
            return true
        }
        return false
    }

    /// Convert a ModelEntry to the Ollama-compatible ModelTag response type
    static func toModelTag(_ entry: ModelEntry) -> ModelTag {
        ModelTag(
            name: "\(entry.name):latest",
            modifiedAt: entry.modifiedAt,
            size: entry.size,
            digest: entry.digest,
            details: ModelDetails(
                format: entry.format,
                family: entry.family,
                parameterSize: entry.parameterSize,
                quantizationLevel: entry.quantizationLevel
            )
        )
    }

    // MARK: - Helpers

    /// Fill in size, digest, modifiedAt from the actual files on disk
    private static func enrichEntry(_ entry: ModelEntry) -> ModelEntry {
        var e = entry
        let fm = FileManager.default

        if fm.fileExists(atPath: e.path) {
            e.size = directorySize(URL(fileURLWithPath: e.path))
        }

        let configURL = URL(fileURLWithPath: e.path).appendingPathComponent("config.json")
        if let attrs = try? fm.attributesOfItem(atPath: configURL.path),
           let date = attrs[.modificationDate] as? Date {
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            e.modifiedAt = fmt.string(from: date)
        } else {
            e.modifiedAt = ollamaTimestamp()
        }

        if let data = try? Data(contentsOf: configURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let modelType = json["model_type"] as? String {
            e.family = modelType
        }

        let raw = "\(e.path):\(e.size)"
        e.digest = "sha256:\(stableHash(raw))"

        return e
    }

    private static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    private static func stableHash(_ string: String) -> String {
        var hash: UInt64 = 5381
        for byte in string.utf8 {
            hash = hash &* 33 &+ UInt64(byte)
        }
        return String(format: "%016llx", hash)
    }
}
