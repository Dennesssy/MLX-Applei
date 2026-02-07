import ArgumentParser
import MLXLMCommon
import Foundation

@main
struct Applei: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "AppleI: Ollama-compatible MLx inference server for macOS",
        version: "0.1.0",
        subcommands: [
            ServeCommand.self,
            RunCommand.self,
            ListCommand.self,
            ShowCommand.self,
            PsCommand.self,
        ]
    )
}

// MARK: - serve

struct ServeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "serve")

    @Option(name: .shortAndLong, help: "Port to listen on")
    var port: Int = 11007

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        let server = try AppleIServer(port: port)
        print("AppleI server listening on http://localhost:\(port)")
        try await server.start()
    }
}

// MARK: - run

struct RunCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "run")

    @Argument(help: "Model name (e.g., glm-flash)")
    var model: String

    @Argument(parsing: .remaining, help: "Prompt text (omit for interactive mode)")
    var prompt: [String] = []

    @Option(name: .shortAndLong, help: "Maximum tokens to generate")
    var maxTokens: Int = 256

    @Option(name: .shortAndLong, help: "Temperature for sampling")
    var temperature: Float = 0.6

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()

        guard let modelPath = ModelManager.resolvePath(for: model) else {
            print("Error: Model '\(model)' not found. Run `applei list` to see available models.")
            throw ExitCode.failure
        }

        let engine = InferenceEngine(modelPath: modelPath, modelName: model)

        print("Loading \(model) from \(modelPath)...")
        try await engine.loadModel()

        let fullPrompt = prompt.joined(separator: " ")

        if fullPrompt.isEmpty {
            try await interactiveMode(engine: engine)
        } else {
            try await streamToStdout(engine: engine, prompt: fullPrompt)
        }
    }

    private func interactiveMode(engine: InferenceEngine) async throws {
        print("Interactive mode. Type /bye to exit, /clear to reset context.\n")
        while true {
            print(">>> ", terminator: "")
            fflush(stdout)
            guard let line = readLine(), !line.isEmpty else { continue }

            if line == "/bye" { break }
            if line == "/clear" {
                await engine.clearHistory()
                print("Context cleared.\n")
                continue
            }

            do {
                let stream = try await engine.chatStream(
                    prompt: line,
                    temperature: temperature,
                    maxTokens: maxTokens
                )
                for try await generation in stream {
                    switch generation {
                    case .chunk(let text):
                        print(text, terminator: "")
                        fflush(stdout)
                    case .info(let info):
                        print("\n[\(String(format: "%.1f", info.tokensPerSecond)) tok/s]")
                    case .toolCall:
                        break
                    }
                }
                print()
            } catch {
                print("\nError: \(error)")
            }
        }
    }

    private func streamToStdout(engine: InferenceEngine, prompt: String) async throws {
        let stream = try await engine.generateStream(
            prompt: prompt,
            maxTokens: maxTokens,
            temperature: temperature
        )
        for await generation in stream {
            switch generation {
            case .chunk(let text):
                print(text, terminator: "")
                fflush(stdout)
            case .info(let info):
                print("\n[\(String(format: "%.1f", info.tokensPerSecond)) tok/s]")
            case .toolCall:
                break
            }
        }
        print()
    }
}

// MARK: - list

struct ListCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list")

    mutating func run() throws {
        try AppleIPaths.ensureDirectories()
        let registry = ModelManager.loadRegistry()

        if registry.isEmpty {
            print("No models found.")
            return
        }

        let header = "NAME".padding(toLength: 20, withPad: " ", startingAt: 0)
            + "FAMILY".padding(toLength: 14, withPad: " ", startingAt: 0)
            + "SIZE".padding(toLength: 10, withPad: " ", startingAt: 0)
            + "QUANT".padding(toLength: 10, withPad: " ", startingAt: 0)
            + "PATH"
        print(header)
        for entry in registry {
            let sizeStr = formatBytes(entry.size)
            let row = entry.name.padding(toLength: 20, withPad: " ", startingAt: 0)
                + entry.family.padding(toLength: 14, withPad: " ", startingAt: 0)
                + sizeStr.padding(toLength: 10, withPad: " ", startingAt: 0)
                + entry.quantizationLevel.padding(toLength: 10, withPad: " ", startingAt: 0)
                + entry.path
            print(row)
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        if bytes >= 1_000_000_000 {
            return String(format: "%.1fGB", Double(bytes) / 1e9)
        } else if bytes >= 1_000_000 {
            return String(format: "%.0fMB", Double(bytes) / 1e6)
        } else {
            return "\(bytes)B"
        }
    }
}

// MARK: - show

struct ShowCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "show")

    @Argument(help: "Model name")
    var model: String

    mutating func run() throws {
        guard let entry = ModelManager.modelInfo(for: model) else {
            print("Error: Model '\(model)' not found.")
            throw ExitCode.failure
        }

        print("  Name:          \(entry.name)")
        print("  Family:        \(entry.family)")
        print("  Parameters:    \(entry.parameterSize)")
        print("  Quantization:  \(entry.quantizationLevel)")
        print("  Format:        \(entry.format)")
        print("  Size:          \(entry.size) bytes")
        print("  Path:          \(entry.path)")
        print("  Modified:      \(entry.modifiedAt)")
        print("  Digest:        \(entry.digest)")
    }
}

// MARK: - ps

struct PsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "ps")

    mutating func run() throws {
        print("No running models. Start the server with `applei serve`.")
    }
}
