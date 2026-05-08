import Foundation

/// Thin bridge to the SML on-device Apple Intelligence CLI at /usr/local/bin/applei.
/// Used when --ondevice flag is passed to `applei run`.
struct OnDeviceEngine {

    static let binaryPath = "/usr/local/bin/applei"

    /// Stream a one-shot prompt through the SML binary, printing output to stdout.
    static func run(prompt: String, model: String? = nil, temperature: Float? = nil, systemPrompt: String? = nil) async throws {
        var args: [String] = []

        if let m = model {
            args += ["--model", m]
        }
        if let t = temperature {
            args += ["--temperature", String(format: "%.2f", t)]
        }
        if let s = systemPrompt {
            args += ["--system", s]
        }

        // Append the prompt as a trailing positional argument
        args.append(prompt)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = args

        // Inherit stdout/stderr so output streams directly to terminal
        process.standardOutput = FileHandle.standardOutput
        process.standardError  = FileHandle.standardError

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            throw OnDeviceError.nonZeroExit(Int(process.terminationStatus))
        }
    }

    /// Interactive REPL — launches the SML binary in --interactive mode.
    static func interactive(model: String? = nil, systemPrompt: String? = nil) throws {
        var args: [String] = ["--interactive"]
        if let m = model { args += ["--model", m] }
        if let s = systemPrompt { args += ["--system", s] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = args
        process.standardInput  = FileHandle.standardInput
        process.standardOutput = FileHandle.standardOutput
        process.standardError  = FileHandle.standardError

        try process.run()
        process.waitUntilExit()
    }

    static func isAvailable() -> Bool {
        FileManager.default.isExecutableFile(atPath: binaryPath)
    }

    enum OnDeviceError: LocalizedError {
        case binaryNotFound
        case nonZeroExit(Int)

        var errorDescription: String? {
            switch self {
            case .binaryNotFound:
                return "On-device SML binary not found at \(binaryPath). Install the Apple Intelligence CLI first."
            case .nonZeroExit(let code):
                return "On-device engine exited with code \(code)."
            }
        }
    }
}
