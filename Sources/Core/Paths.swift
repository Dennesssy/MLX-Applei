import Foundation

/// Centralized path management for ~/.applei/ directory structure
enum AppleIPaths {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".applei")

    static let modelsDir = root.appendingPathComponent("models")
    static let cacheDir = root.appendingPathComponent("cache")
    static let modelsJSON = root.appendingPathComponent("models.json")
    static let configFile = root.appendingPathComponent("config.json")

    /// Ensure all required directories exist. Call once at startup.
    static func ensureDirectories() throws {
        let fm = FileManager.default
        for dir in [root, modelsDir, cacheDir] {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    /// Model-specific directory under ~/.applei/models/<name>/
    static func modelDir(for name: String) -> URL {
        modelsDir.appendingPathComponent(name)
    }
}
