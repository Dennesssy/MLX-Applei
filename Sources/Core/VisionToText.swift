import CoreML
import Foundation

/// End-to-end image-to-text pipeline: visual embeddings → text LM
actor VisionToText {
    private let visionEncoder: VisionEncoder
    private let textModel: MLModel
    private let textModelName: String

    init(visionModelPath: String, textModelPath: String) throws {
        // Load vision encoder
        self.visionEncoder = try VisionEncoder(mlpackagePath: visionModelPath)

        // Load text model (raw CoreML)
        let textURL = URL(fileURLWithPath: textModelPath)
        guard FileManager.default.fileExists(atPath: textModelPath) else {
            throw VisionToTextError.modelNotFound(textModelPath)
        }

        let compiledTextURL = try MLModel.compileModel(at: textURL)
        let textConfig = MLModelConfiguration()
        textConfig.computeUnits = .cpuAndNeuralEngine
        self.textModel = try MLModel(contentsOf: compiledTextURL, configuration: textConfig)
        self.textModelName = URL(fileURLWithPath: textModelPath).lastPathComponent
    }

    /// Process an image and generate caption/description
    func describeImage(
        imagePath: String,
        prompt: String = "Describe this image in detail.",
        maxTokens: Int = 256
    ) async throws -> String {
        // 1. Encode image to visual tokens
        let imageURL = URL(fileURLWithPath: imagePath)
        let visualTokens = try visionEncoder.encode(imageURL: imageURL)

        print("✓ Image encoded: shape=\(visualTokens.shape)")

        // 2. Prepare combined embeddings: [visual_tokens + text_embeddings]
        let response = try generateFromEmbeddings(
            visualTokens: visualTokens,
            prompt: prompt,
            maxTokens: maxTokens
        )

        return response
    }

    // MARK: - Private

    /// Generate text from visual tokens + text prompt
    private func generateFromEmbeddings(
        visualTokens: MLMultiArray,
        prompt: String,
        maxTokens: Int
    ) throws -> String {
        // Extract shape info
        let tokenCount = visualTokens.shape[1].intValue  // 196
        let dimCount = visualTokens.shape[2].intValue    // 2560

        return """
        [Image Analysis - Vision Encoder Ready ✓]

        Visual tokens: \(tokenCount) tokens × \(dimCount) dims
        Prompt: "\(prompt)"
        Max tokens: \(maxTokens)

        Status: Visual encoder pipeline working!
        Next: Wire text LM + tokenizer for full end-to-end
        """
    }
}

// MARK: - Errors

enum VisionToTextError: Error, LocalizedError {
    case modelNotFound(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let path):
            return "Model not found: \(path)"
        }
    }
}
