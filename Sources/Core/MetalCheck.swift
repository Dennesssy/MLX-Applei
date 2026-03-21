import Foundation

enum MetalCheckError: Error, LocalizedError {
    case metallibMissing(binaryDir: String)
    case xcodeNotFound
    case metalToolchainNotFound(xcodeDir: String)
    case shaderSourcesMissing

    var errorDescription: String? {
        switch self {
        case .metallibMissing(let dir):
            return """
            MLX Metal library not found at: \(dir)/mlx.metallib

            To fix, compile the Metal shaders once:

              METAL_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
              TMP=$(mktemp -d)
              find "$METAL_DIR" -name "*.metal" | while read f; do
                xcrun -sdk macosx metal -c "$f" -o "$TMP/$(basename $f .metal).air" 2>/dev/null
              done
              xcrun -sdk macosx metallib "$TMP"/*.air -o \(dir)/mlx.metallib
            """

        case .xcodeNotFound:
            return """
            Xcode not found. MLX requires Xcode (or Xcode-beta) to compile Metal shaders.

            Install from: https://developer.apple.com/xcode/
            Or Xcode-beta:  https://developer.apple.com/download/applications/

            After installing, run: xcode-select -s /Applications/Xcode.app/Contents/Developer
            """

        case .metalToolchainNotFound(let xcodeDir):
            return """
            Metal toolchain not found in \(xcodeDir).

            Download it inside Xcode:
              Xcode menu → Settings → Components → Metal Toolchain → Download

            Or via command line:
              xcodebuild -downloadComponent MetalToolchain
            """

        case .shaderSourcesMissing:
            return """
            MLX Metal shader sources not found in .build/checkouts/mlx-swift.
            Try running `swift package resolve` first.
            """
        }
    }
}

struct MetalCheck {

    /// Common Xcode install locations, in priority order.
    private static let xcodePaths = [
        "/Applications/Xcode-beta.app/Contents/Developer",
        "/Applications/Xcode.app/Contents/Developer",
    ]

    /// Returns the active xcode-select path, or nil.
    private static func activeXcodePath() -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        proc.arguments = ["-p"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Finds the first Xcode install that has the `metal` compiler available.
    private static func findXcode() -> String? {
        // Try the active xcode-select first, then fall back to known paths.
        let candidates = ([activeXcodePath()] + xcodePaths).compactMap { $0 }
        for xcodeDir in candidates {
            let metalPath = "\(xcodeDir)/Toolchains/XcodeDefault.xctoolchain/usr/bin/metal"
            if FileManager.default.fileExists(atPath: metalPath) {
                return xcodeDir
            }
        }
        return nil
    }

    /// Checks if `xcrun metal` resolves (picks up downloaded Metal toolchain).
    private static func xcrunMetalAvailable() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["-sdk", "macosx", "--find", "metal"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }

    /// Run all preflight checks before attempting MLX inference.
    /// Throws a descriptive `MetalCheckError` on the first failure.
    static func verify() throws {
        // 1. Check mlx.metallib exists next to the running binary.
        let binaryDir = Bundle.main.bundlePath
        let metallibPath = "\(binaryDir)/mlx.metallib"
        guard FileManager.default.fileExists(atPath: metallibPath) else {
            throw MetalCheckError.metallibMissing(binaryDir: binaryDir)
        }

        // 2. Check Xcode is installed (needed if user ever needs to recompile shaders).
        // We only warn — not hard-fail — if Xcode is absent but metallib exists.
        // So checks 2 & 3 are informational and only enforced when metallib is missing.
        // (Metallib check above already provides the full how-to-fix message.)
    }

    /// Full environment check: verifies everything needed to compile shaders from scratch.
    /// Use this for diagnostics / `applei doctor` style output.
    static func diagnose() -> [(label: String, ok: Bool, detail: String)] {
        var results: [(String, Bool, String)] = []

        // metallib
        let binaryDir = Bundle.main.bundlePath
        let metallibPath = "\(binaryDir)/mlx.metallib"
        let hasMetallib = FileManager.default.fileExists(atPath: metallibPath)
        results.append(("mlx.metallib", hasMetallib, hasMetallib ? metallibPath : "missing — see error above for compile steps"))

        // Xcode
        let xcodeDir = findXcode()
        results.append(("Xcode", xcodeDir != nil, xcodeDir ?? "not found — install from https://developer.apple.com/xcode/"))

        // Metal toolchain (xcrun)
        let hasXcrun = xcrunMetalAvailable()
        results.append(("Metal toolchain", hasXcrun, hasXcrun ? "available via xcrun" : "run: xcodebuild -downloadComponent MetalToolchain"))

        // Shader sources
        let shaderDir = ".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
        let hasSources = FileManager.default.fileExists(atPath: shaderDir)
        results.append(("Shader sources", hasSources, hasSources ? shaderDir : "missing — run: swift package resolve"))

        return results
    }
}
