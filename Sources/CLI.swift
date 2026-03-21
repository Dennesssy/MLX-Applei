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
            AddCommand.self,
            RmCommand.self,
            ListCommand.self,
            ShowCommand.self,
            PsCommand.self,
            TestVisionCommand.self,
            ModelsCommand.self,
            ConvertCommand.self,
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
        await registerQwen35ModelType()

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
            await server.warmup()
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

    @Option(name: .customLong("context"), help: "KV cache size in tokens (context window). Default: 131072 (128k)")
    var contextSize: Int = 131_072

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        await registerQwen35ModelType()

        // Metal preflight — fail fast with a clear fix message
        do {
            try MetalCheck.verify()
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            throw ExitCode.failure
        }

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
                    maxTokens: maxTokens,
                    contextSize: contextSize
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
        let stream = try await engine.chatStream(
            prompt: prompt,
            temperature: temperature,
            maxTokens: maxTokens,
            contextSize: contextSize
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
    }
}

// MARK: - pull

struct PullCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pull",
        abstract: "Download a pre-converted MLX model from HuggingFace"
    )

    @Argument(help: "HuggingFace model ID (e.g., mlx-community/Qwen3-0.6B-4bit)")
    var modelID: String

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
        let outputURL = URL(fileURLWithPath: outputPath)

        print("📥 Pulling \(modelID) → \(resolvedName)")
        print("📁 Output: \(outputPath)\n")

        // Create output directory
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        // Download from HuggingFace (safetensors format for MLX)
        let downloader = HuggingFaceDownloader()
        try await downloader.downloadModel(
            modelID: modelID,
            to: outputURL
        )

        // Parse model info
        let paramSize = parseParamSize(from: modelID)
        let family = parseFamily(from: modelID)
        let quantization = parseQuantization(from: modelID)

        ModelManager.register(
            name: resolvedName,
            path: outputPath,
            family: family,
            parameterSize: paramSize,
            quantization: quantization
        )

        print("\n✓ Registered '\(resolvedName)'")
        print("▶️  Run with: applei run \(resolvedName)")
    }

    private func isValidModelID(_ id: String) -> Bool {
        id.range(of: #"^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    private func isValidModelName(_ name: String) -> Bool {
        name.range(of: #"^[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil
    }

    private func parseParamSize(from id: String) -> String {
        // Extract size from model ID (e.g., "Qwen3-0.6B" → "0.6B")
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

    private func parseQuantization(from id: String) -> String {
        let lower = id.lowercased()
        if lower.contains("4bit") || lower.contains("4-bit") { return "4bit" }
        if lower.contains("6bit") || lower.contains("6-bit") { return "6bit" }
        if lower.contains("8bit") || lower.contains("8-bit") { return "8bit" }
        if lower.contains("bf16") { return "bf16" }
        return "unknown"
    }
}

/// Downloads pre-converted MLX models from HuggingFace
struct HuggingFaceDownloader {
    
    /// Download all files from a HuggingFace MLX model repo
    func downloadModel(modelID: String, to destination: URL) async throws {
        let session = URLSession.shared
        let parts = modelID.split(separator: "/")
        guard parts.count == 2 else {
            throw NSError(domain: "Invalid model ID", code: 1)
        }
        let owner = String(parts[0])
        let repo = String(parts[1])
        
        // Get file list from HuggingFace API
        let apiURL = URL(string: "https://huggingface.co/api/models/\(owner)/\(repo)/tree/main")!
        print("📋 Fetching file list...")
        
        let (data, _) = try await session.data(from: apiURL)
        let files = try JSONDecoder().decode([HFFile].self, from: data)
        
        // Download each file
        for file in files {
            let isSafetensors = file.path.hasSuffix(".safetensors")
            let isConfig = file.path == "config.json"
            let isTokenizer = file.path.hasPrefix("tokenizer")
            
            guard file.type == "file" && (isSafetensors || isConfig || isTokenizer) else {
                continue
            }
            
            let fileURL = destination.appendingPathComponent(file.path)
            let downloadURL = URL(string: "https://huggingface.co/\(owner)/\(repo)/resolve/main/\(file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!)")!
            
            print("⬇️  Downloading \(file.path)...")
            let (fileData, _) = try await session.data(from: downloadURL)
            try fileData.write(to: fileURL)
            print("   ✓ \(formatBytes(Int64(fileData.count)))")
        }
        
        print("\n✓ Download complete")
    }
    
    private struct HFFile: Decodable {
        let path: String
        let type: String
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

// MARK: - rm

// MARK: - add

struct AddCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "add",
        abstract: "Register a local model directory"
    )

    @Argument(help: "Path to the local model directory")
    var path: String

    @Option(name: .shortAndLong, help: "Name to register the model as")
    var name: String = ""

    @Option(name: .long, help: "Quantization level (e.g. 4bit, 8bit)")
    var quant: String = ""

    mutating func run() throws {
        try AppleIPaths.ensureDirectories()

        let resolvedPath = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: resolvedPath) else {
            print("Error: Path not found: \(resolvedPath)")
            throw ExitCode.failure
        }

        let dirName = URL(fileURLWithPath: resolvedPath).lastPathComponent
        let resolvedName = name.isEmpty ? dirName : name

        // Auto-detect quant from directory name if not provided
        let resolvedQuant: String
        if !quant.isEmpty {
            resolvedQuant = quant
        } else if dirName.contains("4bit") { resolvedQuant = "4bit"
        } else if dirName.contains("8bit") { resolvedQuant = "8bit"
        } else if dirName.contains("2bit") { resolvedQuant = "2bit"
        } else { resolvedQuant = "unknown" }

        ModelManager.register(
            name: resolvedName,
            path: resolvedPath,
            family: "unknown",
            parameterSize: "unknown",
            quantization: resolvedQuant
        )
        print("✓ Registered '\(resolvedName)' → \(resolvedPath)")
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

// MARK: - models (curated model list)

struct ModelsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "models",
        abstract: "List available pre-converted MLX models"
    )

    @Flag(name: .long, help: "Show full model details")
    var verbose: Bool = false

    mutating func run() throws {
        print("📦 Available Pre-Converted MLX Models\n")
        print("These models can be downloaded with `applei pull <model-id>`\n")

        let curatedModels: [CuratedModel] = [
            CuratedModel(
                id: "mlx-community/Qwen3-0.6B-4bit",
                name: "qwen3-0.6b",
                size: "~0.6GB",
                description: "Fast, lightweight Qwen3 for quick tasks"
            ),
            CuratedModel(
                id: "mlx-community/Qwen3-1.7B-4bit",
                name: "qwen3-1.7b",
                size: "~1.7GB",
                description: "Better quality, still fast"
            ),
            CuratedModel(
                id: "mlx-community/Llama-3.2-1B-4bit",
                name: "llama-3.2-1b",
                size: "~1GB",
                description: "Meta's efficient small model"
            ),
            CuratedModel(
                id: "mlx-community/Llama-3.2-3B-4bit",
                name: "llama-3.2-3b",
                size: "~2GB",
                description: "Better reasoning capability"
            ),
            CuratedModel(
                id: "mlx-community/Mistral-7B-v0.3-4bit",
                name: "mistral-7b",
                size: "~4GB",
                description: "Popular 7B model"
            ),
        ]

        for (i, model) in curatedModels.enumerated() {
            print("\(i + 1). \(model.name)")
            print("   ID: \(model.id)")
            print("   Size: \(model.size)")
            if verbose {
                print("   \(model.description)")
            }
            print()
        }

        print("Example:")
        print("  applei pull mlx-community/Qwen3-0.6B-4bit")
        print("  applei pull mlx-community/Qwen3-0.6B-4bit --name my-qwen")
    }

    struct CuratedModel {
        let id: String
        let name: String
        let size: String
        let description: String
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
