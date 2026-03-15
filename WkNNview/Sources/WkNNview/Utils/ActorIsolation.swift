import Foundation

/// Actor for isolated background operations.
actor BackgroundTaskActor {
    private var tasks: [UUID: Task<Void, Never>] = [:]

    /// Run a task with cancellation support.
    func run(id: UUID = UUID(), priority: TaskPriority = .userInitiated, operation: @escaping () async -> Void) {
        // Cancel existing task with same id
        tasks[id]?.cancel()

        tasks[id] = Task(priority: priority) {
            await operation()
            tasks.removeValue(forKey: id)
        }
    }

    /// Cancel a task by id.
    func cancel(id: UUID) {
        tasks[id]?.cancel()
        tasks.removeValue(forKey: id)
    }

    /// Cancel all tasks.
    func cancelAll() {
        for task in tasks.values {
            task.cancel()
        }
        tasks.removeAll()
    }
}

/// Actor for thread-safe caching.
actor CacheActor<T: Sendable> {
    private var cache: [String: T] = [:]
    private var timestamps: [String: Date] = [:]

    /// Set value with expiration.
    func set(_ value: T, forKey key: String, expiresAfter: TimeInterval = 3600) {
        cache[key] = value
        timestamps[key] = Date().addingTimeInterval(expiresAfter)
    }

    /// Get value if not expired.
    func get(_ key: String) -> T? {
        guard let timestamp = timestamps[key],
              timestamp > Date() else {
            cache.removeValue(forKey: key)
            timestamps.removeValue(forKey: key)
            return nil
        }
        return cache[key]
    }

    /// Remove value.
    func remove(_ key: String) {
        cache.removeValue(forKey: key)
        timestamps.removeValue(forKey: key)
    }

    /// Clear all expired entries.
    func clearExpired() {
        let now = Date()
        let expiredKeys = timestamps.filter { $0.value < now }.keys

        for key in expiredKeys {
            cache.removeValue(forKey: key)
            timestamps.removeValue(forKey: key)
        }
    }

    /// Clear all entries.
    func clearAll() {
        cache.removeAll()
        timestamps.removeAll()
    }
}

/// Actor for serializing file operations.
actor FileActor {
    private let queue = DispatchQueue(label: "com.wknnview.file", qos: .userInitiated)

    /// Read file contents.
    func read(url: URL) async throws -> Data {
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let data = try Data(contentsOf: url)
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Write file contents.
    func write(data: Data, to url: URL, options: Data.WritingOptions = []) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try data.write(to: url, options: options)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Check if file exists.
    func exists(url: URL) async -> Bool {
        return await FileManager.default.fileExists(atPath: url.path)
    }

    /// Delete file.
    func delete(url: URL) async throws {
        try await FileManager.default.removeItem(at: url)
    }
}

/// Actor for managing network requests.
actor NetworkActor {
    private var activeTasks: [UUID: Task<Any, Error>] = [:]
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 500 * 1024 * 1024)
        session = URLSession(configuration: config)
    }

    /// Fetch data with cancellation support.
    func fetch(id: UUID = UUID(), url: URL) async throws -> (Data, URLResponse) {
        // Cancel existing request to same URL
        activeTasks[id]?.cancel()

        let task = Task {
            return try await session.data(from: url)
        }
        activeTasks[id] = task

        do {
            let result = try await task.value
            activeTasks.removeValue(forKey: id)
            return result
        } catch {
            activeTasks.removeValue(forKey: id)
            throw error
        }
    }

    /// Cancel request.
    func cancel(id: UUID) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
    }

    /// Cancel all requests.
    func cancelAll() {
        for task in activeTasks.values {
            task.cancel()
        }
        activeTasks.removeAll()
    }
}

/// Global actors for common operations.
enum WkNNActors {
    static let background = BackgroundTaskActor()
    static let imageCache = CacheActor<NSImage>()
    static let dataCache = CacheActor<Data>()
    static let file = FileActor()
    static let network = NetworkActor()
}

/// Sendable wrapper for non-Sendable types.
struct SendableWrapper<T>: @unchecked Sendable {
    let value: T

    init(_ value: T) {
        self.value = value
    }
}

/// Thread-safe value container.
actor SafeValue<T> {
    private var value: T

    init(_ value: T) {
        self.value = value
    }

    func get() -> T {
        return value
    }

    func set(_ newValue: T) {
        value = newValue
    }

    func update(_ transform: (T) -> T) {
        value = transform(value)
    }
}
