import Foundation
import GeminiKit

/// Google Gemini AI search and content generation.
actor GeminiSearch {
    private let gemini: GeminiKit
    private var apiKey: String?

    enum SearchError: Error, LocalizedError {
        case notConfigured
        case apiError(String)

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "Gemini API key not configured. Set GEMINI_API_KEY environment variable."
            case .apiError(let message):
                return "Gemini API error: \(message)"
            }
        }
    }

    init() {
        self.gemini = GeminiKit()
        self.apiKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"]

        if let apiKey {
            self.gemini = GeminiKit(apiKey: apiKey)
        }
    }

    /// Check if Gemini is configured.
    func isConfigured() -> Bool {
        return apiKey != nil
    }

    /// Search and get AI-powered response.
    func search(query: String) async throws -> String {
        guard isConfigured() else {
            throw SearchError.notConfigured
        }

        do {
            let response = try await gemini.generateContent(
                model: .gemini_2_5_flash,
                prompt: query
            )
            return response.text ?? "No response generated"
        } catch {
            throw SearchError.apiError(error.localizedDescription)
        }
    }

    /// Search with web grounding for current information.
    func searchWithWeb(query: String) async throws -> String {
        guard isConfigured() else {
            throw SearchError.notConfigured
        }

        do {
            let response = try await gemini.generateContent(
                model: .gemini_2_5_flash,
                prompt: query,
                tools: [.googleSearch()]
            )
            return response.text ?? "No response generated"
        } catch {
            throw SearchError.apiError(error.localizedDescription)
        }
    }

    /// Multimodal analysis with image.
    func analyze(image: Data, prompt: String) async throws -> String {
        guard isConfigured() else {
            throw SearchError.notConfigured
        }

        do {
            let response = try await gemini.generateContent(
                model: .gemini_2_5_flash,
                messages: [
                    .user(prompt, .imageData(image))
                ]
            )
            return response.text ?? "No response generated"
        } catch {
            throw SearchError.apiError(error.localizedDescription)
        }
    }

    /// Chat session for multi-turn conversation.
    func startChat() -> ChatSession {
        return ChatSession(gemini: gemini)
    }
}

/// Chat session wrapper for stateful conversations.
class ChatSession {
    private let gemini: GeminiKit
    private var history: [GeminiKit.Message] = []

    init(gemini: GeminiKit) {
        self.gemini = gemini
    }

    func send(_ message: String) async throws -> String {
        let userMessage = GeminiKit.Message.user(message)
        history.append(userMessage)

        let response = try await gemini.generateContent(
            model: .gemini_2_5_flash,
            messages: history + [userMessage]
        )

        if let text = response.text {
            history.append(.model(text))
            return text
        }

        throw NSError(domain: "ChatSession", code: -1, userInfo: [NSLocalizedDescriptionKey: "No response"])
    }

    func clear() {
        history.removeAll()
    }
}
