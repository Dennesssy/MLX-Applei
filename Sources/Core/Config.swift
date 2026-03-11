import Foundation

/// Server configuration stored in ~/.applei/config.json
struct ServerConfig: Codable {
    var port: Int
    var warmModels: [String]
    var maxCachedModels: Int
    var keepAliveMinutes: Int

    enum CodingKeys: String, CodingKey {
        case port = "port"
        case warmModels = "warmModels"
        case maxCachedModels = "maxCachedModels"
        case keepAliveMinutes = "keepAliveMinutes"
    }

    static let `default` = ServerConfig(
        port: 11007,
        warmModels: [],
        maxCachedModels: 3,
        keepAliveMinutes: 30
    )
}

/// Configuration manager for server settings
struct ConfigManager {
    static let configURL = AppleIPaths.configFile

    /// Load configuration from disk, returning defaults if not found
    static func load() -> ServerConfig {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            return .default
        }

        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONDecoder().decode(ServerConfig.self, from: data) else {
            return .default
        }

        return config
    }

    /// Save configuration to disk
    static func save(_ config: ServerConfig) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        do {
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: .atomic)
            print("✓ Config saved to \(configURL.path)")
        } catch {
            print("⚠️ Failed to save config: \(error)")
        }
    }

    /// Create default config file if it doesn't exist
    static func ensureConfigExists() {
        if !FileManager.default.fileExists(atPath: configURL.path) {
            save(.default)
            print("✓ Created default config at \(configURL.path)")
        }
    }

    /// Get warm models from config
    static func warmModels() -> [String] {
        load().warmModels
    }

    /// Add a model to warm list
    static func addWarmModel(_ name: String) {
        var config = load()
        if !config.warmModels.contains(name) {
            config.warmModels.append(name)
            save(config)
        }
    }

    /// Remove a model from warm list
    static func removeWarmModel(_ name: String) {
        var config = load()
        config.warmModels.removeAll { $0 == name }
        save(config)
    }
}
