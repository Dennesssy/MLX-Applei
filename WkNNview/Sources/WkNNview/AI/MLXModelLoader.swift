import Foundation
import MLX
import MLXLLM
import MLXLMCommon

/// Loads and manages MLX Swift vision-language models from ~/ml directory.
actor MLXModelLoader {
    enum ModelError: Error, LocalizedError {
        case directoryNotFound
        case noModelsFound
        case loadFailed(String)
        case unsupportedFormat

        var errorDescription: String? {
            switch self {
            case .directoryNotFound:
                return "~/ml directory not found"
            case .noModelsFound:
                return "No ML models found in ~/ml directory"
            case .loadFailed(let reason):
                return "Failed to load model: \(reason)"
            case .unsupportedFormat:
                return "Unsupported model format"
            }
        }
    }

    private let mlDirectory: URL
    private var loadedModel: LLMModel?
    private var modelPath: String?

    init() {
        // Find ~/ml directory
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        self.mlDirectory = homeDir.appendingPathComponent("ml", isDirectory: true)
    }

    /// Check if ML directory exists.
    func hasMLDirectory() -> Bool {
        return FileManager.default.fileExists(atPath: mlDirectory.path)
    }

    /// Scan for available models.
    func scanForModels() async throws -> [ModelInfo] {
        guard hasMLDirectory() else {
            throw ModelError.directoryNotFound
        }

        var models: [ModelInfo] = []

        let enumerator = FileManager.default.enumerator(
            at: mlDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )

        while let url = enumerator.nextObject() as? URL {
            let isModelFile = url.pathExtension == "mlx" ||
                             url.pathExtension == "mlpackage" ||
                             url.pathExtension == "coreml" ||
                             url.lastPathComponent == "tokenizer.json" ||
                             url.lastPathComponent == "config.json"

            if isModelFile {
                let parentDir = url.deletingLastPathComponent().lastPathComponent
                if !models.contains(where: { $0.name == parentDir }) {
                    models.append(ModelInfo(name: parentDir, path: url.deletingLastPathComponent().path))
                }
            }
        }

        if models.isEmpty {
            throw ModelError.noModelsFound
        }

        return models
    }

    /// Load a model by name.
    func loadModel(name: String) async throws {
        let modelURL = mlDirectory.appendingPathComponent(name, isDirectory: true)

        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw ModelError.loadFailed("Model '\(name)' not found")
        }

        do {
            // Try to load as MLX LLM model
            let model = try await loadLLMModel(modelURL)
            loadedModel = model
            modelPath = modelURL.path
            print("Loaded model: \(name)")
        } catch {
            throw ModelError.loadFailed(error.localizedDescription)
        }
    }

    /// Generate text with a prompt.
    func generate(prompt: String, maxTokens: Int = 256) async throws -> String {
        guard let model = loadedModel else {
            throw ModelError.loadFailed("No model loaded")
        }

        do {
            let result = try await LLMGenerate.generate(
                model: model,
                prompt: prompt,
                maxTokens: maxTokens
            )
            return result.text
        } catch {
            throw ModelError.loadFailed(error.localizedDescription)
        }
    }

    /// Check if a model is currently loaded.
    func isModelLoaded() -> Bool {
        return loadedModel != nil
    }

    /// Get the currently loaded model name.
    func getCurrentModel() -> String? {
        return modelPath?.components(separatedBy: "/").last
    }

    /// Unload the current model.
    func unloadModel() {
        loadedModel = nil
        modelPath = nil
    }
}

/// Model information.
struct ModelInfo: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let path: String
}

/// Helper for loading LLM models.
private func loadLLMModel(_ url: URL) async throws -> LLMModel {
    // Use MLXLLM's built-in model loading
    let modelDirectory = ModelDirectory(url: url)
    return try await LLMModel.load(from: modelDirectory)
}

/// Vision-language model wrapper for multimodal tasks.
class VisionLanguageModel {
    private let loader: MLXModelLoader
    private var isVisionCapable = false

    init(loader: MLXModelLoader) {
        self.loader = loader
    }

    /// Load a vision-language model.
    func loadVisionModel(name: String) async throws {
        try await loader.loadModel(name: name)
        // Check if model supports vision (Qwen-VL, Gemma 3, etc.)
        isVisionCapable = name.lowercased().contains("vl") ||
                         name.lowercased().contains("vision") ||
                         name.lowercased().contains("qwen")
    }

    /// Analyze an image with text prompt.
    func analyze(image: Data, prompt: String) async throws -> String {
        guard isVisionCapable else {
            // Fall back to describing that we can't process images
            return "Vision model not loaded. Please load a vision-capable model (Qwen-VL, Gemma 3, etc.)"
        }

        // For now, return a placeholder - actual VLM implementation
        // would need image encoding and multimodal prompt construction
        return try await loader.generate(prompt: prompt)
    }
}
