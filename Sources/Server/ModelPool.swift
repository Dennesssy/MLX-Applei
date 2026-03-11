import Foundation

/// Manages pre-loaded models for fast first-request response
actor ModelPool {
    private var engines: [String: InferenceEngine] = [:]
    private let maxCachedModels: Int

    init(maxCachedModels: Int = 3) {
        self.maxCachedModels = maxCachedModels
    }

    /// Pre-load models on server startup
    func warmup(models: [(name: String, path: String)]) async {
        for (name, path) in models {
            print("🔥 Warming up \(name)...")
            let start = DispatchTime.now()

            do {
                let engine = InferenceEngine(modelPath: path, modelName: name)
                try await engine.loadModel()
                // Run dummy inference to compile Metal shaders
                _ = try await engine.generate(prompt: ".", maxTokens: 1)

                let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
                engines[name] = engine
                print("✓ \(name) ready in \(String(format: "%.0f", ms))ms")
            } catch {
                print("⚠️ Failed to warm \(name): \(error)")
            }
        }
    }

    /// Get or create an engine for the given model name
    func get(modelName: String) async throws -> InferenceEngine {
        if let engine = engines[modelName] {
            return engine
        }

        guard let modelPath = ModelManager.resolvePath(for: modelName) else {
            throw ModelPoolError.modelNotFound(modelName)
        }

        let engine = InferenceEngine(modelPath: modelPath, modelName: modelName)
        try await engine.loadModel()

        // Evict oldest if at capacity
        if engines.count >= maxCachedModels {
            evictOldest()
        }

        engines[modelName] = engine
        return engine
    }

    /// Remove a model from the pool
    func remove(modelName: String) {
        engines.removeValue(forKey: modelName)
    }

    /// List all loaded model names
    func loadedModels() -> [String] {
        Array(engines.keys)
    }

    /// Clear all loaded models
    func clear() {
        engines.removeAll()
    }

    // MARK: - Private

    private func evictOldest() {
        // Remove first (least recently used in insertion order)
        guard let oldest = engines.first else { return }
        print("🗑️ Evicting \(oldest.key) from cache")
        engines.removeValue(forKey: oldest.key)
    }
}

enum ModelPoolError: Error, LocalizedError {
    case modelNotFound(String)
    case loadFailed(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let name):
            return "Model '\(name)' not found in registry"
        case .loadFailed(let reason):
            return "Failed to load model: \(reason)"
        }
    }
}
