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
            PullCommand.self,
            RmCommand.self,
            ListCommand.self,
            ShowCommand.self,
            PsCommand.self,
            TestVisionCommand.self,
        ]
    )
}

// MARK: - serve

struct ServeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "serve")

    @Option(name: .shortAndLong, help: "Port to listen on")
    var port: Int = 11007

    @Option(name: .customLong("warm"), help: "Comma-separated models to pre-load on startup")
    var warmModels: String = ""

    @Flag(name: .long, help: "Use warm models from config file")
    var useConfig: Bool = false

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        ConfigManager.ensureConfigExists()

        // Determine which models to warm
        var modelsToWarm: [String] = []
        if useConfig {
            modelsToWarm = ConfigManager.warmModels()
        } else if !warmModels.isEmpty {
            modelsToWarm = warmModels.split(separator: ",").map(String.init)
        }

        let server = try AppleIServer(port: port, warmModels: modelsToWarm)

        // Warm up models before accepting requests
        if !modelsToWarm.isEmpty {
            print("\n🔥 Warming up models...")
            try await server.warmup()
            print()
        }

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

// MARK: - pull

struct PullCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pull",
        abstract: "Download and convert a model to MLX format"
    )

    @Argument(help: "HuggingFace model ID (e.g., Qwen/Qwen3.5-2B)")
    var modelID: String

    @Option(name: .customLong("q-bits"), help: "Quantization bits (4 or 8)")
    var qBits: Int = 4

    @Option(name: .shortAndLong, help: "Local name to register the model as")
    var name: String = ""

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()

        // Validate modelID format
        guard isValidModelID(modelID) else {
            print("Error: Invalid model ID. Use format: owner/model-name")
            throw ExitCode.failure
        }

        let resolvedName = name.isEmpty
            ? modelID.split(separator: "/").last.map(String.init) ?? modelID
            : name

        // Validate model name
        guard isValidModelName(resolvedName) else {
            print("Error: Invalid model name. Use only [a-zA-Z0-9_-]")
            throw ExitCode.failure
        }

        let outputPath = AppleIPaths.modelDir(for: resolvedName).path

        print("Pulling \(modelID) → \(resolvedName) (\(qBits)-bit MLX)")
        print("Output: \(outputPath)\n")

        // Find mlx_lm.convert
        let mlxConvert = findExecutable("mlx_lm.convert") ?? findExecutable("mlx_lm") ?? "mlx_lm.convert"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: mlxConvert)
        process.arguments = [
            "--hf-path", modelID,
            "--quantize",
            "--q-bits", "\(qBits)",
            "--mlx-path", outputPath
        ]
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            print("\nError: conversion failed (exit \(process.terminationStatus))")
            throw ExitCode.failure
        }

        // Parse size info from model ID for registry
        let paramSize = parseParamSize(from: modelID)
        ModelManager.register(
            name: resolvedName,
            path: outputPath,
            family: parseFamily(from: modelID),
            parameterSize: paramSize,
            quantization: "\(qBits)bit"
        )

        print("\n✓ Registered '\(resolvedName)' — run with: applei run \(resolvedName)")
    }

    private func findExecutable(_ name: String) -> String? {
        let paths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        for dir in paths {
            let full = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: full) { return full }
        }
        return nil
    }

    private func isValidModelID(_ id: String) -> Bool {
        id.range(of: #"^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    private func isValidModelName(_ name: String) -> Bool {
        name.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil
    }

    private func parseParamSize(from id: String) -> String {
        let pattern = #"(\d+\.?\d*)[Bb]"#
        if let range = id.range(of: pattern, options: .regularExpression) {
            return String(id[range]).uppercased()
        }
        return "unknown"
    }

    private func parseFamily(from id: String) -> String {
        let lower = id.lowercased()
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("llama") { return "llama" }
        if lower.contains("mistral") { return "mistral" }
        if lower.contains("gemma") { return "gemma" }
        if lower.contains("glm") { return "glm" }
        return "unknown"
    }
}

// MARK: - rm

struct RmCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Remove a model from the registry"
    )

    @Argument(help: "Model name to remove")
    var model: String

    @Flag(name: .shortAndLong, help: "Also delete model files from disk")
    var deleteFiles: Bool = false

    mutating func run() throws {
        // Validate model name
        guard model.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil else {
            print("Error: Invalid model name")
            throw ExitCode.failure
        }

        guard let entry = ModelManager.modelInfo(for: model) else {
            print("Error: Model '\(model)' not found.")
            throw ExitCode.failure
        }

        if deleteFiles {
            // Safety check: only allow deletion from ~/.applei/models/
            guard entry.path.starts(with: AppleIPaths.modelsDir.path) else {
                print("Error: Model path outside safe directory")
                throw ExitCode.failure
            }

            let url = URL(fileURLWithPath: entry.path)
            if FileManager.default.fileExists(atPath: entry.path) {
                try FileManager.default.removeItem(at: url)
                print("Deleted files at \(entry.path)")
            }
        }

        ModelManager.remove(name: model)
        print("Removed '\(model)' from registry.")
        if !deleteFiles {
            print("(Files kept at \(entry.path) — use --delete-files to remove)")
        }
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

// MARK: - test-vision

struct TestVisionCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "test-vision",
        abstract: "Test image-to-text pipeline"
    )

    @Argument(help: "Path to image file")
    var imagePath: String

    @Option(
        name: .shortAndLong,
        help: "Path to vision model (.mlpackage)"
    )
    var visionModel: String = "/Users/denn/ml/Downloads/CoreML/qwen3_vl_4b_vision.mlpackage"

    @Option(
        name: .shortAndLong,
        help: "Path to text model (.mlpackage)"
    )
    var textModel: String = "/Users/denn/ml/Downloads/CoreML/qwen3_vl_4b_text.mlpackage"

    @Option(
        name: .shortAndLong,
        help: "Prompt to send to the model"
    )
    var prompt: String = "Describe this image."

    mutating func run() async throws {
        print("🔍 Vision-to-Text Test Pipeline")
        print("================================\n")

        // Verify image exists
        guard FileManager.default.fileExists(atPath: imagePath) else {
            print("❌ Image not found: \(imagePath)")
            throw ExitCode.failure
        }
        print("✓ Image: \(imagePath)")

        // Create pipeline
        print("Loading models...")
        let pipeline = try VisionToText(
            visionModelPath: visionModel,
            textModelPath: textModel
        )
        print("✓ Models loaded")

        // Run inference
        print("\nRunning vision encoder...")
        let result = try await pipeline.describeImage(
            imagePath: imagePath,
            prompt: prompt,
            maxTokens: 256
        )

        print("\n📝 Result:\n")
        print(result)
    }
}
