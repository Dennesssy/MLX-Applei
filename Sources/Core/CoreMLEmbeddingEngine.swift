import CoreML
import Foundation

/// Embedding inference on CoreML `.mlpackage` models (e.g., bge-small-en-v1.5).
/// Input: token IDs, Output: embedding vectors + cosine similarity search.
actor CoreMLEmbeddingEngine {
    private var model: MLModel?
    private let modelPath: String
    private let modelName: String
    private(set) var loadDurationNs: Int64 = 0
    private var embeddingOutputName: String = "sentence_embeddings"

    init(modelPath: String, modelName: String = "unknown") {
        self.modelPath = modelPath
        self.modelName = modelName
    }

    func loadModel() async throws {
        let start = DispatchTime.now()
        let url = URL(fileURLWithPath: modelPath)
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine

        let loaded = try await MLModel.load(contentsOf: url, configuration: config)

        // Detect embedding output name
        let outputs = loaded.modelDescription.outputDescriptionsByName.keys
        if outputs.contains("sentence_embeddings") {
            self.embeddingOutputName = "sentence_embeddings"
        } else if outputs.contains("embeddings") {
            self.embeddingOutputName = "embeddings"
        } else if outputs.contains("last_hidden_state") {
            self.embeddingOutputName = "last_hidden_state"
        }

        self.model = loaded
        self.loadDurationNs = Int64(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds)
    }

    func isLoaded() -> Bool { model != nil }

    func unloadModel() { model = nil }

    /// Encode token IDs to embedding vector
    func encodeTokens(_ tokenIds: [Int32]) async throws -> [Float] {
        guard let model = model else { throw EmbeddingEngineError.modelNotLoaded }

        let inputArray = try MLMultiArray(shape: [1, NSNumber(value: tokenIds.count)], dataType: .int32)
        for (i, token) in tokenIds.enumerated() {
            inputArray[i] = NSNumber(value: token)
        }

        let input = try MLDictionaryFeatureProvider(dictionary: ["input_ids": MLFeatureValue(multiArray: inputArray)])
        let output = try await model.prediction(from: input)

        guard let embeddingValue = output.featureValue(for: embeddingOutputName),
              let embeddingArray = embeddingValue.multiArrayValue else {
            throw EmbeddingEngineError.inferenceFailure("Could not extract embedding from output")
        }

        var result: [Float] = []
        for i in 0..<embeddingArray.count {
            result.append((embeddingArray[i] as NSNumber).floatValue)
        }
        return result
    }

    /// Cosine similarity between two embeddings
    static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0, normA: Float = 0, normB: Float = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        let denom = sqrt(normA) * sqrt(normB)
        return denom > 0 ? dot / denom : 0
    }
}

enum EmbeddingEngineError: Error {
    case modelNotLoaded
    case inferenceFailure(String)
}
