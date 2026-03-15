import Foundation
import WebKit

/// Web-compatible Storage API implementation (localStorage + sessionStorage).
actor StorageAPI {
    private var localStorage: [String: String] = [:]
    private var sessionStorage: [String: String] = [:]
    private let persistenceStore: PersistenceStore

    enum StorageError: Error, LocalizedError {
        case quotaExceeded
        case invalidKey
        case persistenceFailed

        var errorDescription: String? {
            switch self {
            case .quotaExceeded:
                return "Storage quota exceeded (5MB limit)"
            case .invalidKey:
                return "Invalid storage key"
            case .persistenceFailed:
                return "Failed to persist storage data"
            }
        }
    }

    /// Quota limits (matching browser standards).
    private let quotaBytes: Int = 5 * 1024 * 1024 // 5MB

    init(persistenceStore: PersistenceStore) {
        self.persistenceStore = persistenceStore
        loadFromPersistence()
    }

    // MARK: - localStorage (persistent)

    /// Get item from localStorage.
    func getItem(_ key: String, from domain: String) -> String? {
        let namespacedKey = namespaced(key, for: domain)
        return localStorage[namespacedKey]
    }

    /// Set item in localStorage.
    func setItem(_ key: String, value: String, for domain: String) throws {
        let namespacedKey = namespaced(key, for: domain)

        guard isValidKey(namespacedKey) else {
            throw StorageError.invalidKey
        }

        // Check quota
        let currentSize = calculateSize()
        let newValueSize = (namespacedKey + value).utf8.count

        if currentSize + newValueSize > quotaBytes {
            throw StorageError.quotaExceeded
        }

        localStorage[namespacedKey] = value
        try? saveToPersistence()
    }

    /// Remove item from localStorage.
    func removeItem(_ key: String, for domain: String) {
        let namespacedKey = namespaced(key, for: domain)
        localStorage.removeValue(forKey: namespacedKey)
        try? saveToPersistence()
    }

    /// Clear all localStorage for domain.
    func clear(for domain: String) {
        localStorage = localStorage.filter { !$0.key.hasPrefix("\(domain):") }
        try? saveToPersistence()
    }

    /// Get all keys for domain.
    func keys(for domain: String) -> [String] {
        return localStorage.keys
            .filter { $0.hasPrefix("\(domain):") }
            .map { String($0.dropFirst("\(domain):".count)) }
    }

    /// Get length for domain.
    func length(for domain: String) -> Int {
        return keys(for: domain).count
    }

    /// Get key at index.
    func key(_ index: Int, for domain: String) -> String? {
        let keys = self.keys(for: domain)
        guard index >= 0 && index < keys.count else { return nil }
        return keys[index]
    }

    // MARK: - sessionStorage (temporary, per-session)

    /// Get item from sessionStorage.
    func getSessionItem(_ key: String, for domain: String) -> String? {
        let namespacedKey = namespaced(key, for: domain)
        return sessionStorage[namespacedKey]
    }

    /// Set item in sessionStorage.
    func setSessionItem(_ key: String, value: String, for domain: String) throws {
        let namespacedKey = namespaced(key, for: domain)

        guard isValidKey(namespacedKey) else {
            throw StorageError.invalidKey
        }

        sessionStorage[namespacedKey] = value
    }

    /// Remove item from sessionStorage.
    func removeSessionItem(_ key: String, for domain: String) {
        let namespacedKey = namespaced(key, for: domain)
        sessionStorage.removeValue(forKey: namespacedKey)
    }

    /// Clear all sessionStorage for domain.
    func clearSession(for domain: String) {
        sessionStorage = sessionStorage.filter { !$0.key.hasPrefix("\(domain):") }
    }

    // MARK: - Private Helpers

    private func namespaced(_ key: String, for domain: String) -> String {
        return "\(domain):\(key)"
    }

    private func isValidKey(_ key: String) -> Bool {
        return !key.isEmpty && key.count <= 1024
    }

    private func calculateSize() -> Int {
        var total = 0
        for (key, value) in localStorage {
            total += (key + value).utf8.count
        }
        return total
    }

    private func loadFromPersistence() {
        localStorage = persistenceStore.loadLocalStorage()
    }

    private func saveToPersistence() throws {
        try persistenceStore.saveLocalStorage(localStorage)
    }

    // MARK: - Import/Export

    /// Export storage data for backup.
    func exportData() -> StorageExportData {
        return StorageExportData(
            localStorage: localStorage,
            sessionStorage: sessionStorage,
            timestamp: Date()
        )
    }

    /// Import storage data from backup.
    func importData(_ data: StorageExportData) throws {
        localStorage = data.localStorage
        sessionStorage = data.sessionStorage
        try saveToPersistence()
    }
}

/// Storage export data structure.
struct StorageExportData: Codable {
    let localStorage: [String: String]
    let sessionStorage: [String: String]
    let timestamp: Date
}

/// WKWebView extension for Storage API.
extension WKWebView {
    /// Inject Storage API polyfill into web page.
    func injectStorageAPI(storage: StorageAPI) async {
        let js = """
        (function() {
            // Storage API implementation
            const domain = window.location.hostname;

            // localStorage
            window.localStorage = {
                _data: {},
                setItem: function(key, value) {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'localStorage',
                        action: 'setItem',
                        key: key,
                        value: String(value),
                        domain: domain
                    });
                },
                getItem: function(key) {
                    return window.webkit.messageHandlers.storage.postMessage({
                        type: 'localStorage',
                        action: 'getItem',
                        key: key,
                        domain: domain
                    });
                },
                removeItem: function(key) {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'localStorage',
                        action: 'removeItem',
                        key: key,
                        domain: domain
                    });
                },
                clear: function() {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'localStorage',
                        action: 'clear',
                        domain: domain
                    });
                },
                get length() {
                    // Implemented via native bridge
                },
                key: function(index) {
                    // Implemented via native bridge
                }
            };

            // sessionStorage (similar implementation)
            window.sessionStorage = {
                _data: {},
                setItem: function(key, value) {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'sessionStorage',
                        action: 'setItem',
                        key: key,
                        value: String(value),
                        domain: domain
                    });
                },
                getItem: function(key) {
                    return window.webkit.messageHandlers.storage.postMessage({
                        type: 'sessionStorage',
                        action: 'getItem',
                        key: key,
                        domain: domain
                    });
                },
                removeItem: function(key) {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'sessionStorage',
                        action: 'removeItem',
                        key: key,
                        domain: domain
                    });
                },
                clear: function() {
                    window.webkit.messageHandlers.storage.postMessage({
                        type: 'sessionStorage',
                        action: 'clear',
                        domain: domain
                    });
                }
            };
        })();
        """
        await evaluateJavaScript(js)
    }
}
