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
            BrowseCommand.self,
            AddCommand.self,
            RmCommand.self,
            ListCommand.self,
            ShowCommand.self,
            PsCommand.self,
            DoctorCommand.self,
            TestVisionCommand.self,
            ModelsCommand.self,
            ConvertCommand.self,
            CopyCommand.self,
            MenuBarCommand.self,
            CompletionCommand.self,
        ]
    )
}

// MARK: - serve

struct ServeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "serve")

    @Option(name: .shortAndLong, help: "Port to listen on")
    var port: Int = 11007

    @Option(name: .customLong("warm"), help: "Comma-separated models to pre-load (overrides config)")
    var warmModels: String = ""

    @Option(name: .customLong("idle"), help: "Auto-shutdown after N minutes of inactivity (0 to disable)")
    var idleTimeout: Int = 0

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        ConfigManager.ensureConfigExists()
        await registerQwen35ModelType()

        let missing = ModelManager.refreshRegistry()
        if missing > 0 {
            alog("⚠️  \(missing) registered model(s) have missing paths — run `applei list` to review")
        }

        // Always read warm models from config; --warm overrides
        var modelsToWarm: [String] = ConfigManager.warmModels()
        if !warmModels.isEmpty {
            modelsToWarm = warmModels.split(separator: ",").map(String.init)
        }

        let server = try AppleIServer(
            port: port,
            warmModels: modelsToWarm,
            idleTimeoutMinutes: idleTimeout
        )

        // Warm up models before accepting requests
        if !modelsToWarm.isEmpty {
            alog("\n🔥 Warming up models...")
            await server.warmup()
            alog()
        }

        alog("AppleI server listening on http://localhost:\(port)")
        if idleTimeout > 0 {
            alog("⏰ Auto-shutdown after \(idleTimeout) minutes of inactivity")
        }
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

    @Option(name: .customLong("context"), help: "KV cache size in tokens (context window). Default: 32768 (32k)")
    var contextSize: Int = 32_768

    @Flag(name: .customLong("ondevice"), help: "Route to the SML on-device Apple Intelligence engine (/usr/local/bin/applei) instead of MLX")
    var onDevice: Bool = false

    @Option(name: .customLong("system"), help: "Custom system instructions (on-device mode only)")
    var systemPrompt: String = ""

    mutating func run() async throws {
        // --- On-device SML path ---
        if onDevice {
            guard OnDeviceEngine.isAvailable() else {
                fputs("Error: On-device engine not found at \(OnDeviceEngine.binaryPath)\n", stderr)
                throw ExitCode.failure
            }
            let fullPrompt = prompt.joined(separator: " ")
            let sys: String? = systemPrompt.isEmpty ? nil : systemPrompt
            alog("🍎 Routing to on-device SML engine...")
            if fullPrompt.isEmpty {
                try OnDeviceEngine.interactive(model: model == "ondevice" ? nil : model, systemPrompt: sys)
            } else {
                try await OnDeviceEngine.run(prompt: fullPrompt, model: model == "ondevice" ? nil : model, temperature: temperature, systemPrompt: sys)
            }
            return
        }

        // --- MLX / CoreML path ---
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
            alog("Error: Model '\(model)' not found. Run `applei list` to see available models.")
            throw ExitCode.failure
        }

        let entry  = ModelManager.modelInfo(for: model)
        let backend = entry?.backend ?? ModelManager.detectBackend(at: modelPath)

        let engine: AnyEngine
        switch backend {
        case "coreml":
            let tokDir = entry?.tokenizerDir ?? ""
            let cml = CoreMLTextEngine(modelPath: modelPath, modelName: model, tokenizerDir: tokDir)
            alog("Loading \(model) [CoreML] from \(modelPath)...")
            try await cml.loadModel()
            engine = .coreml(cml)
        default:
            let mlx = InferenceEngine(modelPath: modelPath, modelName: model)
            alog("Loading \(model) [MLX] from \(modelPath)...")
            try await mlx.loadModel()
            engine = .mlx(mlx)
        }

        let fullPrompt = prompt.joined(separator: " ")

        if fullPrompt.isEmpty {
            try await interactiveMode(engine: engine)
        } else {
            try await streamToStdout(engine: engine, prompt: fullPrompt)
        }
    }

    private func interactiveMode(engine: AnyEngine) async throws {
        alog("Interactive mode. Type /bye to exit, /clear to reset context.\n")
        while true {
            alog(">>> ", terminator: "")
            fflush(stdout)
            guard let line = readLine(), !line.isEmpty else { continue }

            if line == "/bye" { break }
            if line == "/clear" {
                await engine.clearHistory()
                alog("Context cleared.\n")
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
                        alog(text, terminator: "")
                        fflush(stdout)
                    case .info(let info):
                        alog("\n[\(String(format: "%.1f", info.tokensPerSecond)) tok/s]")
                    case .toolCall:
                        break
                    }
                }
                alog()
            } catch {
                alog("\nError: \(error)")
            }
        }
    }

    private func streamToStdout(engine: AnyEngine, prompt: String) async throws {
        let stream = try await engine.chatStream(
            prompt: prompt,
            temperature: temperature,
            maxTokens: maxTokens,
            contextSize: contextSize
        )
        for try await generation in stream {
            switch generation {
            case .chunk(let text):
                alog(text, terminator: "")
                fflush(stdout)
            case .info(let info):
                alog("\n[\(String(format: "%.1f", info.tokensPerSecond)) tok/s]")
            case .toolCall:
                break
            }
        }
        alog()
    }
}

// MARK: - pull

struct PullCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pull",
        abstract: "Download a model from HuggingFace (MLX or CoreML)"
    )

    @Argument(help: "HuggingFace model ID (e.g., mlx-community/Qwen3-0.6B-4bit)")
    var modelID: String

    @Option(name: .shortAndLong, help: "Local name to register the model as")
    var name: String = ""

    @Option(name: .customLong("backend"), help: "Backend type: mlx (default) or coreml")
    var backend: String = "mlx"

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        await registerQwen35ModelType()

        // Validate modelID format
        guard isValidModelID(modelID) else {
            alog("Error: Invalid model ID. Use format: owner/model-name")
            throw ExitCode.failure
        }

        let resolvedName = name.isEmpty
            ? modelID.split(separator: "/").last.map(String.init) ?? modelID
            : name

        // Validate model name
        guard isValidModelName(resolvedName) else {
            alog("Error: Invalid model name. Use only [a-zA-Z0-9_-]")
            throw ExitCode.failure
        }

        let outputPath = AppleIPaths.modelDir(for: resolvedName).path
        let outputURL = URL(fileURLWithPath: outputPath)

        alog("📥 Pulling \(modelID) → \(resolvedName)")
        alog("📁 Output: \(outputPath)\n")

        // Create output directory
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        // Download from HuggingFace
        let downloader = HuggingFaceDownloader()
        try await downloader.downloadModel(
            modelID: modelID,
            to: outputURL,
            backend: backend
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
            quantization: quantization,
            backend: backend
        )

        alog("\n✓ Registered '\(resolvedName)'")

        // --- Chat template check ---
        checkChatTemplate(at: outputURL)

        // --- Auto inference speed test ---
        alog("\n🧪 Running inference test...")
        do {
            try MetalCheck.verify()
            let engine = InferenceEngine(modelPath: outputPath, modelName: resolvedName)
            try await engine.loadModel()
            let testPrompt = "Hello, what can you do? Answer in one sentence."
            let stream = try await engine.chatStream(
                prompt: testPrompt,
                temperature: 0.0,
                maxTokens: 64,
                contextSize: 4096
            )
            var outputTokens = ""
            var tokensPerSecond: Double = 0
            for try await generation in stream {
                switch generation {
                case .chunk(let text):
                    outputTokens += text
                case .info(let info):
                    tokensPerSecond = info.tokensPerSecond
                case .toolCall:
                    break
                }
            }
            alog("   Response: \(outputTokens.trimmingCharacters(in: .whitespacesAndNewlines))")
            alog("   Speed: \(String(format: "%.1f", tokensPerSecond)) tok/s")
            ModelManager.recordBenchmark(name: resolvedName, tokensPerSecond: tokensPerSecond)
        } catch {
            alog("⚠️  Inference test skipped: \(error.localizedDescription)")
        }

        alog("\n▶️  Run with: applei run \(resolvedName)")
    }

    private func checkChatTemplate(at modelDir: URL) {
        let tokenizerConfigURL = modelDir.appendingPathComponent("tokenizer_config.json")
        guard let data = try? Data(contentsOf: tokenizerConfigURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            alog("⚠️  Chat template: could not read tokenizer_config.json")
            return
        }
        if let template = json["chat_template"] as? String, !template.isEmpty {
            alog("✓ Chat template: present")
        } else {
            alog("⚠️  Chat template: MISSING — prompts will use raw text format (suboptimal quality)")
            alog("   Fix: provide a tokenizer_config.json with a 'chat_template' field")
        }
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
        if lower.contains("bge") || lower.contains("embed") { return "embedding" }
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("llama") { return "llama" }
        if lower.contains("mistral") { return "mistral" }
        if lower.contains("gemma") { return "gemma" }
        if lower.contains("glm") { return "glm" }
        if lower.contains("bert") { return "bert" }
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

/// Downloads pre-converted MLX or CoreML models from HuggingFace
struct HuggingFaceDownloader {

    /// Download all files from a HuggingFace model repo (MLX .safetensors or CoreML .mlpackage)
    func downloadModel(modelID: String, to destination: URL, backend: String = "mlx") async throws {
        let session = URLSession.shared
        let parts = modelID.split(separator: "/")
        guard parts.count == 2 else {
            throw NSError(domain: "Invalid model ID", code: 1)
        }
        let owner = String(parts[0])
        let repo = String(parts[1])

        alog("📋 Fetching file list...")

        // Recursively fetch all files from HuggingFace API
        var allFiles: [HFFile] = []
        try await fetchFilesRecursive(session: session, owner: owner, repo: repo, path: "", into: &allFiles)

        // Determine which files to download based on backend
        let filesToDownload: [HFFile]
        if backend == "coreml" {
            // For CoreML: .mlpackage directory (all files within), config.json, tokenizer
            filesToDownload = allFiles.filter { file in
                file.type == "file" && (
                    file.path.contains(".mlpackage/") ||
                    file.path == "config.json" ||
                    file.path.hasPrefix("tokenizer") ||
                    file.path.hasPrefix("vocab") ||
                    file.path.hasPrefix("merges.txt")
                )
            }
        } else {
            // For MLX: .safetensors, config.json, tokenizer files
            filesToDownload = allFiles.filter { file in
                file.type == "file" && (
                    file.path.hasSuffix(".safetensors") ||
                    file.path == "config.json" ||
                    file.path.hasPrefix("tokenizer") ||
                    file.path.hasPrefix("vocab") ||
                    file.path.hasPrefix("merges.txt")
                )
            }
        }

        // Download each file, creating directories as needed
        for file in filesToDownload {
            let fileURL = destination.appendingPathComponent(file.path)

            // Ensure directory exists
            let dirURL = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

            let downloadURL = URL(string: "https://huggingface.co/\(owner)/\(repo)/resolve/main/\(file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!)")!

            alog("⬇️  Downloading \(file.path)...")
            let (fileData, _) = try await session.data(from: downloadURL)
            try fileData.write(to: fileURL)
            alog("   ✓ \(formatBytes(Int64(fileData.count)))")
        }

        alog("\n✓ Download complete")
    }

    private func fetchFilesRecursive(session: URLSession, owner: String, repo: String, path: String, into files: inout [HFFile]) async throws {
        let pathSuffix = path.isEmpty ? "" : "/\(path)"
        let apiURL = URL(string: "https://huggingface.co/api/models/\(owner)/\(repo)/tree/main\(pathSuffix)")!

        let (data, _) = try await session.data(from: apiURL)
        let items = try JSONDecoder().decode([HFFile].self, from: data)

        for item in items {
            if item.type == "file" {
                files.append(item)
            } else if item.type == "directory" {
                try await fetchFilesRecursive(session: session, owner: owner, repo: repo, path: item.path, into: &files)
            }
        }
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

    @Argument(help: "Path to the local model directory or .mlpackage")
    var path: String

    @Option(name: .shortAndLong, help: "Name to register the model as")
    var name: String = ""

    @Option(name: .long, help: "Quantization level (e.g. 4bit, 8bit)")
    var quant: String = ""

    @Option(name: .long, help: "Backend: mlx (default) or coreml — auto-detected if omitted")
    var backend: String = ""

    @Option(name: .long, help: "Path to tokenizer directory (required for CoreML text models)")
    var tokenizer: String = ""

    mutating func run() throws {
        try AppleIPaths.ensureDirectories()

        let resolvedPath = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: resolvedPath) else {
            alog("Error: Path not found: \(resolvedPath)")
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

        let resolvedBackend  = backend.isEmpty ? nil : backend
        let resolvedTokenizer = (tokenizer as NSString).expandingTildeInPath

        ModelManager.register(
            name: resolvedName,
            path: resolvedPath,
            family: "unknown",
            parameterSize: "unknown",
            quantization: resolvedQuant,
            backend: resolvedBackend,
            tokenizerDir: resolvedTokenizer
        )

        let detectedBackend = resolvedBackend ?? ModelManager.detectBackend(at: resolvedPath)
        alog("✓ Registered '\(resolvedName)' [\(detectedBackend)] → \(resolvedPath)")
        if detectedBackend == "coreml" && resolvedTokenizer.isEmpty {
            alog("  ⚠️  No tokenizer specified. Add one with: applei add \(resolvedPath) --tokenizer <dir>")
        }
    }
}

// MARK: - rm

struct RmCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Remove models from the registry"
    )

    @Argument(help: "Model names to remove (one or more)")
    var models: [String]

    @Flag(name: .shortAndLong, help: "Also delete model files from disk")
    var deleteFiles: Bool = false

    mutating func run() throws {
        // Validate each model name
        for model in models {
            guard model.range(of: #"^[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil else {
                alog("Error: Invalid model name '\(model)'")
                throw ExitCode.failure
            }
        }

        if models.count > 1 {
            alog("Removing \(models.count) models...")
        }

        var removedCount = 0
        var failedCount = 0

        for model in models {
            guard let entry = ModelManager.modelInfo(for: model) else {
                alog("⚠️  Model '\(model)' not found, skipping.")
                failedCount += 1
                continue
            }

            if deleteFiles {
                // Safety check: only allow deletion from ~/.applei/models/
                guard entry.path.starts(with: AppleIPaths.modelsDir.path) else {
                    alog("⚠️  Model '\(model)' path outside safe directory, skipping files.")
                    failedCount += 1
                    continue
                }

                let url = URL(fileURLWithPath: entry.path)
                if FileManager.default.fileExists(atPath: entry.path) {
                    try FileManager.default.removeItem(at: url)
                    alog("  Deleted files: \(entry.path)")
                }
            }

            ModelManager.remove(name: model)
            alog("  Removed '\(model)' from registry.")
            if !deleteFiles {
                alog("  (Files kept at \(entry.path) — use --delete-files to remove)")
            }
            removedCount += 1
        }

        alog("\n✅ Complete: \(removedCount) removed, \(failedCount) failed/skipped")
    }
}

// MARK: - list

struct ListCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list")

    mutating func run() throws {
        try AppleIPaths.ensureDirectories()
        let registry = ModelManager.loadRegistry()

        if registry.isEmpty {
            alog("No models found.")
            return
        }

        let header = "NAME".padding(toLength: 20, withPad: " ", startingAt: 0)
            + "TYPE".padding(toLength: 8, withPad: " ", startingAt: 0)
            + "FAMILY".padding(toLength: 14, withPad: " ", startingAt: 0)
            + "SIZE".padding(toLength: 10, withPad: " ", startingAt: 0)
            + "QUANT".padding(toLength: 10, withPad: " ", startingAt: 0)
            + "PATH"
        alog(header)
        for entry in registry {
            let sizeStr = formatBytes(entry.size)
            let typeStr = modelType(entry)
            let row = entry.name.padding(toLength: 20, withPad: " ", startingAt: 0)
                + typeStr.padding(toLength: 8, withPad: " ", startingAt: 0)
                + entry.family.padding(toLength: 14, withPad: " ", startingAt: 0)
                + sizeStr.padding(toLength: 10, withPad: " ", startingAt: 0)
                + entry.quantizationLevel.padding(toLength: 10, withPad: " ", startingAt: 0)
                + entry.path
            alog(row)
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

    private func modelType(_ entry: ModelManager.ModelEntry) -> String {
        if entry.backend == "coreml" { return "CoreML" }
        if entry.format.lowercased().contains("mlpackage") || entry.path.hasSuffix(".mlpackage") {
            return "CoreML"
        }
        if entry.format.lowercased().contains("mlmodel") || entry.path.hasSuffix(".mlmodel") {
            return "CoreML"
        }
        return "MLX"
    }
}

// MARK: - show

struct ShowCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "show")

    @Argument(help: "Model name")
    var model: String

    mutating func run() throws {
        guard let entry = ModelManager.modelInfo(for: model) else {
            alog("Error: Model '\(model)' not found.")
            throw ExitCode.failure
        }

        alog("  Name:          \(entry.name)")
        alog("  Family:        \(entry.family)")
        alog("  Parameters:    \(entry.parameterSize)")
        alog("  Quantization:  \(entry.quantizationLevel)")
        alog("  Format:        \(entry.format)")
        alog("  Size:          \(entry.size) bytes")
        alog("  Path:          \(entry.path)")
        alog("  Modified:      \(entry.modifiedAt)")
        alog("  Digest:        \(entry.digest)")
        if entry.benchmarkTokPerSec > 0 {
            alog("  Benchmark:     \(String(format: "%.1f", entry.benchmarkTokPerSec)) tok/s")
        }
    }
}

// MARK: - ps

struct PsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "ps")

    mutating func run() throws {
        alog("No running models. Start the server with `applei serve`.")
    }
}

// MARK: - doctor

struct DoctorCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "doctor",
        abstract: "Show device profile, environment checks, and model benchmarks"
    )

    mutating func run() throws {
        let divider = String(repeating: "─", count: 52)

        // ── Device ─────────────────────────────────────────────
        alog("\n  Device")
        alog("  \(divider)")
        if let info = DeviceProfile.collect() {
            let ramStr = String(format: "%.0f GB unified", info.ramGB)
            let wsStr  = String(format: "%.0f GB working set", info.workingSetGB)
            let bwMult: Double
            switch info.performanceLevel {
            case .entry: bwMult = 1.0
            case .pro:   bwMult = 1.5
            case .max:   bwMult = 2.0
            case .ultra: bwMult = 2.5
            }
            let bwEst = info.chipFamily.memoryBandwidthGBs > 0
                ? Int(Double(info.chipFamily.memoryBandwidthGBs) * bwMult) : 0
            let bwStr = bwEst > 0 ? "\(bwEst) GB/s (est.)" : "—"
            let neStr  = info.chipFamily.neuralEngineTOPS > 0
                ? String(format: "%.0f TOPS", info.chipFamily.neuralEngineTOPS) : "—"
            alog("  Chip             \(info.chipName)")
            alog("  Generation       \(info.chipFamily.rawValue) \(info.performanceLevel.rawValue)")
            alog("  RAM              \(ramStr)")
            alog("  GPU working set  \(wsStr)")
            alog("  Memory bandwidth \(bwStr)")
            alog("  Neural Engine    \(neStr)")
            alog("  Thermal          \(info.thermalState)")
            alog("  Batch size (rec) \(info.recommendedBatchSize)")
        } else {
            alog("  ⚠️  Could not read Metal device info")
        }

        // ── Environment ─────────────────────────────────────────
        alog("\n  Environment")
        alog("  \(divider)")
        let checks = MetalCheck.diagnose()
        for (label, ok, detail) in checks {
            let icon = ok ? "✓" : "✗"
            let pad  = label.padding(toLength: 18, withPad: " ", startingAt: 0)
            alog("  \(icon)  \(pad) \(detail)")
        }

        // ── Storage ──────────────────────────────────────────────
        alog("\n  Storage")
        alog("  \(divider)")
        if let info = DeviceProfile.collect() {
            let totalStr = String(format: "%.0f GB", info.storageTotalGB)
            let freeStr  = String(format: "%.0f GB", info.storageFreeGB)
            let fsStr    = "\(info.isAPFS ? "APFS" : "HFS+") · \(info.isSSD ? "SSD" : "HDD")"
            alog("  Total            \(totalStr)   Free  \(freeStr)")
            alog("  Filesystem       \(fsStr)")
            alog("  Model capacity   \(info.modelFitRecommendation)")
        }

        // ── Model Benchmarks ─────────────────────────────────────
        alog("\n  Model Benchmarks")
        alog("  \(divider)")
        let registry = ModelManager.loadRegistry()
        let hasBenchmarks = registry.contains { $0.benchmarkTokPerSec > 0 }
        if registry.isEmpty {
            alog("  No models registered. Run: applei pull <model>")
        } else {
            for entry in registry {
                let tps = entry.benchmarkTokPerSec > 0
                    ? String(format: "%.1f tok/s", entry.benchmarkTokPerSec)
                    : "not tested"
                let name   = entry.name.padding(toLength: 24, withPad: " ", startingAt: 0)
                let params = entry.parameterSize.padding(toLength: 6, withPad: " ", startingAt: 0)
                let quant  = entry.quantizationLevel.padding(toLength: 6, withPad: " ", startingAt: 0)
                let backend = entry.backend.uppercased()
                alog("  \(name) \(tps.padding(toLength: 14, withPad: " ", startingAt: 0)) \(params) \(quant) \(backend)")
            }
            if !hasBenchmarks {
                alog("\n  Run `applei pull <model>` to auto-benchmark on download.")
            }
        }
        alog()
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
        alog("📦 Available Pre-Converted MLX Models\n")
        alog("These models can be downloaded with `applei pull <model-id>`\n")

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
            alog("\(i + 1). \(model.name)")
            alog("   ID: \(model.id)")
            alog("   Size: \(model.size)")
            if verbose {
                alog("   \(model.description)")
            }
            alog()
        }

        alog("Example:")
        alog("  applei pull mlx-community/Qwen3-0.6B-4bit")
        alog("  applei pull mlx-community/Qwen3-0.6B-4bit --name my-qwen")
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
        alog("🔍 Vision-to-Text Test Pipeline")
        alog("================================\n")

        // Verify image exists
        guard FileManager.default.fileExists(atPath: imagePath) else {
            alog("❌ Image not found: \(imagePath)")
            throw ExitCode.failure
        }
        alog("✓ Image: \(imagePath)")

        // Create pipeline
        alog("Loading models...")
        let pipeline = try VisionToText(
            visionModelPath: visionModel,
            textModelPath: textModel
        )
        alog("✓ Models loaded")

        // Run inference
        alog("\nRunning vision encoder...")
        let result = try await pipeline.describeImage(
            imagePath: imagePath,
            prompt: prompt,
            maxTokens: 256
        )

        alog("\n📝 Result:\n")
        alog(result)
    }
}

// MARK: - menubar

struct MenuBarCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "menubar",
        abstract: "Launch AppleI with menu bar icon"
    )

    @Option(name: .shortAndLong, help: "Port to listen on")
    var port: Int = 11007

    @Option(name: .customLong("idle"), help: "Auto-shutdown after N minutes of inactivity (default: 30, 0 to disable)")
    var idleTimeout: Int = 30

    @Option(name: .customLong("warm"), help: "Comma-separated models to pre-load on startup")
    var warmModels: String = ""

    mutating func run() async throws {
        try AppleIPaths.ensureDirectories()
        
        // Initialize menu bar app
        let menuBarApp = MenuBarApp.shared
        menuBarApp.start()
        
        // Start the server with the specified idle timeout
        let warmModelsArray = warmModels.split(separator: ",").map(String.init)
        
        do {
            let server = try AppleIServer(
                port: port,
                warmModels: warmModelsArray,
                idleTimeoutMinutes: idleTimeout
            )
            
            // Store reference in menu bar app for control
            // (In a real implementation, we'd have better state management)
            
            alog("Starting AppleI server with menu bar icon...")
            alog("Idle timeout: \(idleTimeout) minutes")
            alog("Menu bar icon should appear in the menu bar")
            alog("Click it to access controls")
            alog("\nPress Ctrl+C to stop the server and menu bar app\n")
            
            // Run server in background
            Task {
                do {
                    try await server.start()
                } catch {
                    alog("Server error: \(error)")
                }
            }
            
            // Keep the menu bar app running
            // The menu bar runs on the main thread, so we need to keep this task alive
            runMainLoop()
            
        } catch {
            alog("Failed to start server: \(error)")
            throw ExitCode.failure
        }
    }
}

// Helper to keep main run loop alive (for menu bar app)
func runMainLoop() {
    RunLoop.main.run()
}

// MARK: - completion

struct CompletionCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "completion",
        abstract: "Generate shell completion scripts for zsh/bash"
    )

    @Argument(help: "Shell type: bash or zsh")
    var shell: String

    func run() throws {
        let modelNames = ModelManager.availableModels().joined(separator: " ")

        switch shell.lowercased() {
        case "zsh":
            generateZshCompletion(models: modelNames)
        case "bash":
            generateBashCompletion(models: modelNames)
        default:
            fputs("Error: Unknown shell '\(shell)'. Use 'bash' or 'zsh'.\n", stderr)
            throw ExitCode.failure
        }
    }

    private func generateZshCompletion(models: String) {
        let completion = """
        #compdef applei

        _applei_commands() {
            local commands=(
                "serve:Start the Ollama-compatible HTTP server"
                "run:Run a model with a prompt"
                "pull:Download a model from HuggingFace"
                "add:Register a local model"
                "rm:Remove a registered model"
                "list:Show registered models"
                "show:Show Ollama-compatible endpoints"
                "ps:Show running models"
                "doctor:Check system compatibility"
                "test-vision:Test vision inference"
                "models:Manage models"
                "convert:Convert PyTorch to MLX"
                "copy:Copy model files"
                "menubar:Launch with menu bar icon"
                "completion:Generate shell completions"
            )
            _describe 'command' commands
        }

        _applei_models() {
            local models=(\(models.split(separator: " ").joined(separator: " ")))
            _describe 'model' models
        }

        _applei() {
            local context state line
            _arguments \
                '1: :_applei_commands' \
                '*::args:->args'

            case "$state" in
                args)
                    case ${words[1]} in
                        run)
                            _arguments '1: :_applei_models' '--temperature[Sampling temperature (0.0-1.0)]:' '--max-tokens[Max tokens to generate]:' '--context[Context window size]:' '--ondevice[Use on-device SML engine]'
                            ;;
                        add)
                            _arguments '--name[Model name]:' '1:path:_files'
                            ;;
                    esac
                    ;;
            esac
        }

        _applei "$@"
        """
        print(completion)
    }

    private func generateBashCompletion(models: String) {
        let completion = """
        _applei_completion() {
            local cur prev words cword
            COMPREPLY=()
            cur="${COMP_WORDS[COMP_CWORD]}"
            prev="${COMP_WORDS[COMP_CWORD-1]}"

            local commands="serve run pull add rm list show ps doctor test-vision models convert copy menubar completion"
            local models="\(models)"

            if [[ $COMP_CWORD -eq 1 ]]; then
                COMPREPLY=($(compgen -W "$commands" -- "$cur"))
            elif [[ "${COMP_WORDS[1]}" == "run" ]]; then
                if [[ $COMP_CWORD -eq 2 ]]; then
                    COMPREPLY=($(compgen -W "$models" -- "$cur"))
                elif [[ "$prev" == "--temperature" || "$prev" == "-t" ]]; then
                    COMPREPLY=($(compgen -W "0.0 0.5 0.6 0.7 0.8 0.9 1.0" -- "$cur"))
                elif [[ "$cur" == -* ]]; then
                    COMPREPLY=($(compgen -W "--temperature --max-tokens --context --ondevice --system" -- "$cur"))
                fi
            elif [[ "${COMP_WORDS[1]}" == "add" ]]; then
                if [[ "$prev" == "--name" ]]; then
                    return
                elif [[ "$cur" == -* ]]; then
                    COMPREPLY=($(compgen -W "--name" -- "$cur"))
                fi
            fi
        }

        complete -o bashdefault -o default -o nospace -F _applei_completion applei
        """
        print(completion)
    }
}
