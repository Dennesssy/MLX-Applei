import ArgumentParser
import NIO
import Foundation

@main
struct Applei: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "AppleI: Ollama-like MLx inference server for macOS",
        version: "0.1.0",
        subcommands: [ServeCommand.self, RunCommand.self, ListCommand.self]
    )
}

struct ServeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "serve")

    @Option(name: .shortAndLong, help: "Port to listen on")
    var port: Int = 11007

    mutating func run() async throws {
        let server = try AppleIServer(port: port)
        print("Starting AppleI server on http://localhost:\(port)")
        try await server.start()
    }
}

struct RunCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "run")

    @Argument(help: "Model name (e.g., glm-flash)")
    var model: String

    @Argument(parsing: .remaining, help: "Prompt text")
    var prompt: [String]

    @Option(name: .shortAndLong, help: "Maximum tokens to generate")
    var maxTokens: Int = 256

    @Option(name: .shortAndLong, help: "Temperature for sampling")
    var temperature: Float = 0.7

    mutating func run() async throws {
        let fullPrompt = prompt.joined(separator: " ")

        guard let modelPath = ModelManager.resolvePath(for: model) else {
            print("Error: Model '\(model)' not found")
            throw ExitCode.failure
        }

        let engine = InferenceEngine(modelPath: modelPath)

        print("Loading model from \(modelPath)...")
        try await engine.loadModel()
        print("Model loaded. Generating response...\n")

        do {
            let response = try await engine.generate(
                prompt: fullPrompt,
                maxTokens: maxTokens,
                temperature: temperature
            )
            print(response)
        } catch {
            print("Error: \(error)")
            throw ExitCode.failure
        }
    }
}

struct ListCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list")

    mutating func run() throws {
        let models = ModelManager.availableModels()
        print("Available models:")
        for model in models {
            if let info = ModelManager.modelInfo(for: model) {
                print("- \(model) (\(info.type), \(info.path))")
            } else {
                print("- \(model)")
            }
        }
    }
}
