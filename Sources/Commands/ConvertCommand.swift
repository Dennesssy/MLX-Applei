import Foundation
import ArgumentParser

/// Convert HuggingFace PyTorch models to MLX format using mlx-lm Python package.
/// This is a Swift wrapper around the Python mlx-lm.convert tool.
struct ConvertCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Convert a PyTorch model from HuggingFace to MLX format",
        discussion: """
        Requires Python and mlx-lm package installed:
          pip install mlx-lm

        Example:
          applei convert Qwen/Qwen3.5-0.8B --output ~/ml/qwen-0.8b-mlx --quantize 4bit
        """
    )

    @Argument(help: "HuggingFace model ID or path to PyTorch model")
    var modelID: String

    @Option(help: "Output directory for MLX model (default: ~/ml/<model-name>)")
    var output: String?

    @Option(help: "Quantization: 4bit, 8bit, or none (default: none)")
    var quantize: String = "none"

    @Option(help: "Quantization group size (default: 64)")
    var groupSize: Int = 64

    @Option(help: "Number of threads for conversion (default: auto)")
    var threads: Int?

    func validate() throws {
        let validQuant = ["none", "4bit", "8bit"]
        guard validQuant.contains(quantize.lowercased()) else {
            throw ValidationError("Quantization must be one of: \(validQuant.joined(separator: ", "))")
        }

        if let q = Int(quantize.replacingOccurrences(of: "bit", with: "")),
           !(4...8).contains(q) {
            throw ValidationError("Unsupported quantization bits: \(quantize)")
        }
    }

    func run() async throws {
        print("🔄 Converting model: \(modelID)")

        // Determine output path
        let outputPath: String
        if let explicitOutput = output {
            outputPath = explicitOutput
        } else {
            let modelName = modelID.split(separator: "/").last.map(String.init) ?? modelID
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            outputPath = "\(home)/ml/\(modelName)-mlx"
        }

        // Build Python command
        var pythonArgs = [
            "-m", "mlx_lm.convert",
            "--hf-path", modelID,
            "--mlx-path", outputPath
        ]

        // Add quantization if specified
        if quantize.lowercased() != "none" {
            pythonArgs += ["-q", "--q-bits", quantize.replacingOccurrences(of: "bit", with: "")]
            if let bits = Int(quantize.replacingOccurrences(of: "bit", with: "")),
               bits == 4 || bits == 8 {
                pythonArgs += ["--q-group-size", "\(groupSize)"]
            }
        }

        // Add threads if specified
        if let threads = threads, threads > 0 {
            pythonArgs += ["--threads", "\(threads)"]
        }

        print("Running: python \(pythonArgs.joined(separator: " "))")
        print("Output: \(outputPath)")

        // Execute Python conversion
        let result = Shell.run(
            command: "python",
            arguments: pythonArgs
        )

        switch result {
        case .success(let output):
            print("✅ Conversion successful")
            print(output)
            print("📁 Model saved to: \(outputPath)")
            print("💡 Register with applei: applei register \(outputPath)")

        case .failure(let error):
            print("❌ Conversion failed: \(error)")
            print("\n💡 Ensure you have mlx-lm installed:")
            print("   pip install mlx-lm")
            throw ExitCode(1)
        }
    }
}

// MARK: - Simple Shell Runner

enum Shell {
    static func run(command: String, arguments: [String] = []) -> Result<String, Error> {
        let process = Process()
        let pipe = Pipe()
        let errorPipe = Pipe()

        // Find python executable
        let pythonPaths = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        let pythonExecutable: String
        if command == "python" || command == "python3" {
            // Find available python
            for path in pythonPaths {
                if FileManager.default.fileExists(atPath: path) {
                    pythonExecutable = path
                    break
                }
            }
            pythonExecutable = "/usr/bin/python3" // fallback
        } else {
            pythonExecutable = "/usr/bin/\(command)"
        }

        process.executableURL = URL(fileURLWithPath: pythonExecutable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            return .failure(error)
        }

        let outputData = pipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()

        let output = String(data: outputData, encoding: .utf8) ?? ""
        let error = String(data: errorData, encoding: .utf8) ?? ""

        process.waitUntilExit()

        if process.terminationStatus == 0 {
            return .success(output)
        } else {
            let combinedError = error.isEmpty ? output : (output + "\n" + error)
            return .failure(NSError(domain: "Shell", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: combinedError]))
        }
    }
}
