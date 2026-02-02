import MLXLLM
import MLXLMCommon
import Foundation

/// Manages model loading and inference using mlx-swift-lm
actor InferenceEngine {
    private var modelContainer: ModelContainer?
    private let modelPath: String

    init(modelPath: String) {
        self.modelPath = modelPath
    }

    /// Load the model from disk using LLMModelFactory
    func loadModel() async throws {
        let config = ModelConfiguration(directory: URL(fileURLWithPath: modelPath))
        self.modelContainer = try await MLXLLM.LLMModelFactory.shared.loadContainer(configuration: config)
    }

    /// Generate text given a prompt
    func generate(prompt: String, maxTokens: Int = 256, temperature: Float = 0.7) async throws -> String {
        guard let container = modelContainer else {
            throw InferenceError.modelNotLoaded
        }

        // Prepare input
        let userInput = UserInput(prompt: prompt)
        let input = try await container.prepare(input: userInput)

        // Set parameters
        var parameters = GenerateParameters(temperature: temperature)
        parameters.maxTokens = maxTokens

        // Generate via AsyncStream
        let stream = try await container.generate(input: input, parameters: parameters)

        var fullText = ""
        for await generation in stream {
            if case .chunk(let text) = generation {
                fullText += text
            }
        }
        return fullText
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

        let userInput = UserInput(prompt: prompt)
        let input = try await container.prepare(input: userInput)

        var parameters = GenerateParameters(temperature: temperature)
        parameters.maxTokens = maxTokens

        let stream = try await container.generate(input: input, parameters: parameters)

        for await generation in stream {
            if case .chunk(let text) = generation {
                await onToken(text)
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
