import Foundation

// MARK: - Ollama-compatible response types

/// Streaming chunk for /api/generate
struct GenerateResponse: Codable {
    let model: String
    let createdAt: String
    var response: String
    var done: Bool
    var totalDuration: Int64?
    var loadDuration: Int64?
    var promptEvalCount: Int?
    var promptEvalDuration: Int64?
    var evalCount: Int?
    var evalDuration: Int64?

    enum CodingKeys: String, CodingKey {
        case model
        case createdAt = "created_at"
        case response, done
        case totalDuration = "total_duration"
        case loadDuration = "load_duration"
        case promptEvalCount = "prompt_eval_count"
        case promptEvalDuration = "prompt_eval_duration"
        case evalCount = "eval_count"
        case evalDuration = "eval_duration"
    }
}

/// Streaming chunk for /api/chat
struct ChatResponse: Codable {
    let model: String
    let createdAt: String
    var message: ChatMessage
    var done: Bool
    var totalDuration: Int64?
    var loadDuration: Int64?
    var promptEvalCount: Int?
    var promptEvalDuration: Int64?
    var evalCount: Int?
    var evalDuration: Int64?

    enum CodingKeys: String, CodingKey {
        case model
        case createdAt = "created_at"
        case message, done
        case totalDuration = "total_duration"
        case loadDuration = "load_duration"
        case promptEvalCount = "prompt_eval_count"
        case promptEvalDuration = "prompt_eval_duration"
        case evalCount = "eval_count"
        case evalDuration = "eval_duration"
    }
}

/// Chat message matching Ollama format
struct ChatMessage: Codable {
    let role: String
    let content: String
}

/// Request body for /api/generate
struct GenerateRequest: Codable {
    let model: String
    let prompt: String
    var stream: Bool?
    var temperature: Float?
    var topP: Float?
    var topK: Int?
    var maxTokens: Int?
    var system: String?
    var keepAlive: String?

    enum CodingKeys: String, CodingKey {
        case model, prompt, stream, temperature
        case topP = "top_p"
        case topK = "top_k"
        case maxTokens = "max_tokens"
        case system
        case keepAlive = "keep_alive"
    }
}

/// Request body for /api/chat
struct ChatRequest: Codable {
    let model: String
    let messages: [ChatMessage]
    var stream: Bool?
    var temperature: Float?
    var topP: Float?
    var topK: Int?
    var maxTokens: Int?
    var keepAlive: String?

    enum CodingKeys: String, CodingKey {
        case model, messages, stream, temperature
        case topP = "top_p"
        case topK = "top_k"
        case maxTokens = "max_tokens"
        case keepAlive = "keep_alive"
    }
}

/// Model info returned by /api/tags
struct ModelTag: Codable {
    let name: String
    let modifiedAt: String
    let size: Int64
    let digest: String
    let details: ModelDetails

    enum CodingKeys: String, CodingKey {
        case name
        case modifiedAt = "modified_at"
        case size, digest, details
    }
}

struct ModelDetails: Codable {
    let format: String
    let family: String
    let parameterSize: String
    let quantizationLevel: String

    enum CodingKeys: String, CodingKey {
        case format, family
        case parameterSize = "parameter_size"
        case quantizationLevel = "quantization_level"
    }
}

struct TagsResponse: Codable {
    let models: [ModelTag]
}

/// Model info returned by /api/show
struct ShowResponse: Codable {
    let name: String
    let modifiedAt: String
    let size: Int64
    let digest: String
    let details: ModelDetails
    let modelfile: String
    let parameters: String

    enum CodingKeys: String, CodingKey {
        case name
        case modifiedAt = "modified_at"
        case size, digest, details, modelfile, parameters
    }
}

/// Running model info for /api/ps
struct RunningModel: Codable {
    let name: String
    let model: String
    let size: Int64
    let digest: String
    let details: ModelDetails
    let expiresAt: String
    let sizeVram: Int64

    enum CodingKeys: String, CodingKey {
        case name, model, size, digest, details
        case expiresAt = "expires_at"
        case sizeVram = "size_vram"
    }
}

struct PsResponse: Codable {
    let models: [RunningModel]
}

// MARK: - Shared encoder

let jsonEncoder: JSONEncoder = {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    return enc
}()

/// ISO 8601 timestamp for Ollama compatibility
func ollamaTimestamp() -> String {
    let fmt = ISO8601DateFormatter()
    fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fmt.string(from: Date())
}

/// Encode a response to a newline-delimited JSON Data chunk
func encodeChunk<T: Encodable>(_ value: T) -> Data? {
    guard var data = try? jsonEncoder.encode(value) else { return nil }
    data.append(0x0A) // newline
    return data
}
