import Foundation

/// Manages the model registry and paths
struct ModelManager {
    private static let modelsDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".applei/models.json")

    private static let modelAliases: [String: String] = [
        "glm-flash": "/Users/denn/ML/glm-4.7-flash-4bit",
        "llama": "/Users/denn/ML/llama-3.2-1b-4bit",
        "llama-1b": "/Users/denn/ML/llama-3.2-1b-4bit"
    ]

    /// Resolve a model name to its full path
    static func resolvePath(for modelName: String) -> String? {
        // Check if it's an alias
        if let path = modelAliases[modelName] {
            return path
        }
        
        // Check if it's already a full path
        if FileManager.default.fileExists(atPath: modelName) {
            return modelName
        }
        
        return nil
    }

    /// Get all available models
    static func availableModels() -> [String] {
        return Array(modelAliases.keys)
    }

    /// Get model info
    static func modelInfo(for name: String) -> ModelInfo? {
        guard let path = resolvePath(for: name) else { return nil }
        
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: path) else { return nil }

        let configPath = URL(fileURLWithPath: path).appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configPath),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let modelType = json["model_type"] as? String ?? "unknown"
        let hiddenSize = json["hidden_size"] as? Int ?? 0

        return ModelInfo(
            name: name,
            path: path,
            type: modelType,
            hiddenSize: hiddenSize
        )
    }
}

struct ModelInfo {
    let name: String
    let path: String
    let type: String
    let hiddenSize: Int
}
