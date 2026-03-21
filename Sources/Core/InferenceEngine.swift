import MLXLLM
import MLXLMCommon
import Foundation

/// Manages model loading, inference, and lifecycle using mlx-swift-lm
actor InferenceEngine {
    private var modelContainer: ModelContainer?
    private var chatSession: ChatSession?
    private let modelPath: String
    private let modelName: String

    /// Timestamp when model was last used (for keep_alive expiry)
    private var lastUsed: Date = Date()

    /// Performance info from the last generation
    private(set) var lastCompletionInfo: GenerateCompletionInfo?

    /// Load duration in nanoseconds
    private(set) var loadDurationNs: Int64 = 0

    init(modelPath: String, modelName: String = "unknown") {
        self.modelPath = modelPath
        self.modelName = modelName
    }

    // MARK: - Model Lifecycle

    func loadModel() async throws {
        let start = DispatchTime.now()
        let config = ModelConfiguration(directory: URL(fileURLWithPath: modelPath))
        let container = try await LLMModelFactory.shared.loadContainer(configuration: config)
        self.modelContainer = container
        self.chatSession = ChatSession(container)
        self.lastUsed = Date()
        let end = DispatchTime.now()
        self.loadDurationNs = Int64(end.uptimeNanoseconds - start.uptimeNanoseconds)
    }

    func isLoaded() -> Bool {
        modelContainer != nil
    }

    func unloadModel() {
        modelContainer = nil
        chatSession = nil
        lastCompletionInfo = nil
    }

    /// Seconds since last inference request
    func idleTime() -> TimeInterval {
        Date().timeIntervalSince(lastUsed)
    }

    // MARK: - Streaming Generation (Primary API)

    /// Stream tokens for a raw prompt. Returns an AsyncThrowingStream of (text, info?) pairs.
    /// Each yield is a text chunk. The final GenerateCompletionInfo is captured in lastCompletionInfo.
    func generateStream(
        prompt: String,
        maxTokens: Int = 256,
        temperature: Float = 0.6
    ) async throws -> AsyncStream<Generation> {
        guard let container = modelContainer else {
            throw InferenceError.modelNotLoaded
        }
        lastUsed = Date()

        let userInput = UserInput(prompt: prompt)
        let input = try await container.prepare(input: userInput)

        let parameters = GenerateParameters(
            maxTokens: maxTokens,
            temperature: temperature
        )

        return try await container.generate(input: input, parameters: parameters)
    }

    /// Stream a chat response using ChatSession (multi-turn with history)
    func chatStream(
        prompt: String,
        temperature: Float = 0.6,
        maxTokens: Int = 256,
        contextSize: Int? = nil
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        guard let session = chatSession else {
            throw InferenceError.modelNotLoaded
        }
        lastUsed = Date()
        var params = GenerateParameters(maxTokens: maxTokens, temperature: temperature)
        params.maxKVSize = contextSize
        session.generateParameters = params
        return session.streamDetails(to: prompt, images: [], videos: [])
    }

    // MARK: - Convenience: Collect Full Response

    func generate(
        prompt: String,
        maxTokens: Int = 256,
        temperature: Float = 0.6
    ) async throws -> String {
        let stream = try await generateStream(
            prompt: prompt,
            maxTokens: maxTokens,
            temperature: temperature
        )

        var fullText = ""
        for await generation in stream {
            switch generation {
            case .chunk(let text):
                fullText += text
            case .info(let info):
                self.lastCompletionInfo = info
            case .toolCall:
                break
            }
        }
        return fullText
    }

    /// Chat with full response (convenience)
    func chat(
        prompt: String,
        maxTokens: Int = 256,
        temperature: Float = 0.6,
        contextSize: Int? = nil
    ) async throws -> String {
        guard let session = chatSession else {
            throw InferenceError.modelNotLoaded
        }
        lastUsed = Date()
        var params = GenerateParameters(maxTokens: maxTokens, temperature: temperature)
        params.maxKVSize = contextSize
        session.generateParameters = params
        return try await session.respond(to: prompt)
    }

    /// Clear chat history for a fresh conversation
    func clearHistory() async {
        await chatSession?.clear()
    }
}

enum InferenceError: Error, LocalizedError {
    case modelNotLoaded
    case generationFailed(String)

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded:
            return "No model is currently loaded"
        case .generationFailed(let reason):
            return "Generation failed: \(reason)"
        }
    }
}
