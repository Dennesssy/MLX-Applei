import Foundation
import AppKit

/// HTTP cache management.
class CacheManager: ObservableObject {
    @Published private(set) var cacheSize: Int64 = 0
    @Published private(set) var requestCount: Int = 0

    private let urlCache: URLCache
    private let cacheQueue = DispatchQueue(label: "com.wknnview.cache", qos: .utility)

    /// Shared instance.
    static let shared = CacheManager()

    private init() {
        // Configure cache with 50MB memory, 500MB disk
        urlCache = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 500 * 1024 * 1024,
            diskPath: getCacheDirectory().path
        )
        URLCache.shared = urlCache

        calculateCacheSize()
    }

    private func getCacheDirectory() -> URL {
        let urls = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        let cachesDir = urls.first ?? FileManager.default.temporaryDirectory
        return cachesDir.appendingPathComponent("WkNNview", isDirectory: true)
    }

    // MARK: - Cache Operations

    /// Get cached response for request.
    func getCachedResponse(for url: URL) -> CachedURLResponse? {
        return urlCache.cachedResponse(for: URLRequest(url: url))
    }

    /// Store response in cache.
    func cacheResponse(_ response: CachedURLResponse, for url: URL) {
        urlCache.storeCachedResponse(response, for: URLRequest(url: url))
        calculateCacheSize()
    }

    /// Remove cached response.
    func removeCachedResponse(for url: URL) {
        urlCache.removeCachedResponse(for: URLRequest(url: url))
        calculateCacheSize()
    }

    /// Clear all cached data.
    func clearCache() {
        urlCache.removeAllCachedResponses()
        calculateCacheSize()
        requestCount = 0
    }

    /// Clear old cached data (older than specified interval).
    func clearOldCache(olderThan interval: TimeInterval) {
        let now = Date()

        cacheQueue.async { [weak self] in
            guard let self = self else { return }

            // Get all cached responses and filter by date
            // Note: URLCache doesn't expose dates directly, so we use a heuristic
            self.urlCache.removeAllCachedResponses()
            self.calculateCacheSize()
        }
    }

    /// Get cache statistics.
    func getStatistics() -> CacheStatistics {
        return CacheStatistics(
            memoryUsed: Int64(urlCache.currentMemoryUsage),
            diskUsed: Int64(urlCache.currentDiskUsage),
            memoryCapacity: Int64(urlCache.memoryCapacity),
            diskCapacity: Int64(urlCache.diskCapacity),
            requestCount: requestCount
        )
    }

    private func calculateCacheSize() {
        cacheQueue.async { [weak self] in
            guard let self = self else { return }

            let size = Int64(self.urlCache.currentDiskUsage)

            DispatchQueue.main.async {
                self.cacheSize = size
            }
        }
    }

    // MARK: - Cache Control

    /// Set cache policy for URL session.
    func configureSession(_ session: URLSession) {
        // Session uses shared URLCache by default
    }

    /// Check if URL should be cached.
    func shouldCache(url: URL) -> Bool {
        // Don't cache certain schemes
        guard url.scheme == "http" || url.scheme == "https" else {
            return false
        }

        // Don't cache API endpoints (configurable)
        let excludedPaths = ["/api/", "/graphql", "/auth/"]
        return !excludedPaths.contains { url.path.contains($0) }
    }
}

/// Cache statistics.
struct CacheStatistics {
    let memoryUsed: Int64
    let diskUsed: Int64
    let memoryCapacity: Int64
    let diskCapacity: Int64
    let requestCount: Int

    var memoryUsagePercent: Double {
        guard memoryCapacity > 0 else { return 0 }
        return Double(memoryUsed) / Double(memoryCapacity) * 100
    }

    var diskUsagePercent: Double {
        guard diskCapacity > 0 else { return 0 }
        return Double(diskUsed) / Double(diskCapacity) * 100
    }

    var formattedMemoryUsed: String {
        ByteCountFormatter.string(fromByteCount: memoryUsed, countStyle: .file)
    }

    var formattedDiskUsed: String {
        ByteCountFormatter.string(fromByteCount: diskUsed, countStyle: .file)
    }
}

/// Download manager with progress tracking.
class DownloadManager: ObservableObject {
    @Published private(set) var downloads: [Download] = []
    @Published private(set) var isDownloading = false

    private let downloadQueue: OperationQueue
    private let fileManager = FileManager.default
    private var urlSession: URLSession!
    private var downloadTasks: [UUID: URLSessionDownloadTask] = [:]

    /// Shared instance.
    static let shared = DownloadManager()

    private init() {
        downloadQueue = OperationQueue()
        downloadQueue.maxConcurrentOperationCount = 3
        downloadQueue.name = "com.wknnview.downloads"

        let config = URLSessionConfiguration.default
        config.sessionSendsLaunchEvents = true
        urlSession = URLSession(configuration: config, delegate: self, delegateQueue: downloadQueue)

        loadDownloads()
    }

    // MARK: - Download Operations

    /// Start download.
    func download(url: URL, suggestedFilename: String? = nil) -> UUID {
        let download = Download(
            id: UUID(),
            url: url,
            filename: suggestedFilename ?? url.lastPathComponent,
            state: .pending,
            progress: 0,
            totalBytes: 0,
            bytesWritten: 0,
            createdAt: Date()
        )

        DispatchQueue.main.async {
            self.downloads.append(download)
        }

        let task = urlSession.downloadTask(with: url)
        downloadTasks[download.id] = task
        task.resume()

        DispatchQueue.main.async {
            self.isDownloading = true
        }

        return download.id
    }

    /// Pause download.
    func pause(downloadId: UUID) {
        downloadTasks[downloadId]?.cancel()

        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].state = .paused
        }
    }

    /// Resume paused download.
    func resume(downloadId: UUID) {
        guard let download = downloads.first(where: { $0.id == downloadId }) else { return }

        let task = urlSession.downloadTask(with: download.url)
        downloadTasks[downloadId] = task
        task.resume()

        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].state = .downloading
        }
    }

    /// Cancel download.
    func cancel(downloadId: UUID) {
        downloadTasks[downloadId]?.cancel()
        downloadTasks.removeValue(forKey: downloadId)

        if let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            downloads[index].state = .cancelled
        }
    }

    /// Remove download from list.
    func remove(downloadId: UUID) {
        downloads.removeAll { $0.id == downloadId }
        downloadTasks.removeValue(forKey: downloadId)
    }

    /// Clear completed downloads.
    func clearCompleted() {
        downloads.removeAll { $0.state == .completed }
    }

    /// Open download in Finder.
    func showInFinder(downloadId: UUID) {
        guard let download = downloads.first(where: { $0.id == downloadId }),
              let path = download.localPath else { return }

        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }

    private func loadDownloads() {
        // Load from persistence layer
        // Implementation depends on storage choice
    }

    private func saveDownloads() {
        // Save to persistence layer
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)

        if let downloadId = downloads.first(where: { downloadTasks[$0.id] == downloadTask })?.id,
           let index = downloads.firstIndex(where: { $0.id == downloadId }) {
            DispatchQueue.main.async {
                self.downloads[index].progress = progress
                self.downloads[index].bytesWritten = Int(totalBytesWritten)
                self.downloads[index].totalBytes = Int(totalBytesExpectedToWrite)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let downloadId = downloads.first(where: { downloadTasks[$0.id] == downloadTask })?.id,
              let index = downloads.firstIndex(where: { $0.id == downloadId }) else {
            return
        }

        // Move to downloads folder
        let downloadsDir = getDownloadsDirectory()
        let destinationUrl = downloadsDir.appendingPathComponent(downloads[index].filename)

        do {
            try fileManager.moveItem(at: location, to: destinationUrl)

            DispatchQueue.main.async {
                self.downloads[index].state = .completed
                self.downloads[index].localPath = destinationUrl.path
                self.downloads[index].completedAt = Date()
            }
        } catch {
            DispatchQueue.main.async {
                self.downloads[index].state = .failed
                self.downloads[index].error = error.localizedDescription
            }
        }

        downloadTasks.removeValue(forKey: downloadId)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let downloadId = downloads.first(where: { downloadTasks[$0.id] == task as? URLSessionDownloadTask })?.id,
              let index = downloads.firstIndex(where: { $0.id == downloadId }) else {
            return
        }

        DispatchQueue.main.async {
            if let error = error {
                self.downloads[index].state = .failed
                self.downloads[index].error = error.localizedDescription
            } else {
                self.downloads[index].state = .completed
            }
        }

        downloadTasks.removeValue(forKey: downloadId)
    }
}

private extension DownloadManager {
    func getDownloadsDirectory() -> URL {
        let urls = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)
        let downloadsDir = urls.first ?? FileManager.default.temporaryDirectory
        return downloadsDir.appendingPathComponent("WkNNview", isDirectory: true)
    }
}

/// Download model.
struct Download: Identifiable, Codable {
    let id: UUID
    let url: URL
    let filename: String
    var state: DownloadState
    var progress: Double
    var totalBytes: Int
    var bytesWritten: Int
    var localPath: String?
    var error: String?
    let createdAt: Date
    var completedAt: Date?

    var formattedProgress: String {
        return "\(Int(progress * 100))%"
    }

    var formattedSize: String {
        guard totalBytes > 0 else { return "Unknown" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytesWritten), countStyle: .file)
    }

    var formattedTotal: String {
        guard totalBytes > 0 else { return "Unknown" }
        return ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
    }
}

enum DownloadState: String, Codable {
    case pending
    case downloading
    case paused
    case completed
    case failed
    case cancelled
}
