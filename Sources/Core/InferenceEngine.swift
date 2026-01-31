import MLXLLM
import MLXLMCommon
import Foundation

/// Manages model loading and inference using mlx-swift-lm's ModelFactory
actor InferenceEngine {
    private var modelContainer: ModelContainer?
    private let modelPath: String

    init(modelPath: String) {
        self.modelPath = modelPath
    }

    /// Load the model from disk using ModelFactory.shared
    func loadModel() async throws {
        let config = ModelConfiguration(directory: URL(fileURLWithPath: modelPath))
        self.modelContainer = try await MLXLMCommon.ModelFactory.shared.loadContainer(configuration: config)
    }

    /// Generate text given a prompt
    func generate(prompt: String, maxTokens: Int = 256, temperature: Float = 0.7) async throws -> String {
        guard let container = modelContainer else {
            throw InferenceError.modelNotLoaded
        }

        var result = ""

        try await container.perform { context in
            let input = UserInput(prompt: prompt)

            // Use the generate function with a callback to collect tokens
            try await MLXLMCommon.generate(
                input: input,
                context: context,
                maxTokens: maxTokens,
                temperature: temperature
            ) { token in
                result += token
            }
        }

        return result
    }

    /// Stream generated tokens one by one
    func generateStreaming(
        prompt: String,
        maxTokens: Int = 256,
        temperature: Float = 0.7,
        onToken: @escaping (String) async -> Void
    ) async throws {
        guard let container = modelContainer else {
            throw InferenceError.modelNotLoaded
        }

        try await container.perform { context in
            let input = UserInput(prompt: prompt)

            // Use the generate function with streaming callback
            try await MLXLMCommon.generate(
                input: input,
                context: context,
                maxTokens: maxTokens,
                temperature: temperature
            ) { token in
                await onToken(token)
            }
        }
    }

    /// Check if model is loaded
    func isLoaded() -> Bool {
        return modelContainer != nil
    }
}

enum InferenceError: Error {
    case modelNotLoaded
    case generationFailed(String)
}
