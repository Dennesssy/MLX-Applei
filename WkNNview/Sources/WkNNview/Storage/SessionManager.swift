import Foundation
import AppKit

/// Manages browser sessions with persistence.
actor SessionManager {
    private var sessions: [Session] = []
    private var currentSessionId: UUID?
    private let persistenceStore: PersistenceStore

    private let sessionsKey = "com.wknnview.sessions"

    init(persistenceStore: PersistenceStore) {
        self.persistenceStore = persistenceStore
        loadSessions()
    }

    // MARK: - Session Management

    /// Create a new session.
    func createSession(title: String = "New Session") -> Session {
        let session = Session(
            id: UUID(),
            title: title,
            createdAt: Date(),
            lastVisited: Date(),
            tabs: [],
            isPinned: false
        )
        sessions.append(session)
        currentSessionId = session.id
        saveSessions()
        return session
    }

    /// Get current session.
    func getCurrentSession() -> Session? {
        guard let currentId = currentSessionId,
              let session = sessions.first(where: { $0.id == currentId }) else {
            return nil
        }
        return session
    }

    /// Get all sessions.
    func getAllSessions() -> [Session] {
        return sessions.sorted { $0.lastVisited > $1.lastVisited }
    }

    /// Switch to session.
    func switchToSession(_ sessionId: UUID) {
        guard sessions.contains(where: { $0.id == sessionId }) else { return }
        currentSessionId = sessionId

        // Update last visited
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].lastVisited = Date()
            saveSessions()
        }
    }

    /// Close session.
    func closeSession(_ sessionId: UUID) {
        sessions.removeAll { $0.id == sessionId }

        if currentSessionId == sessionId {
            currentSessionId = sessions.last?.id
        }

        saveSessions()
    }

    /// Update session.
    func updateSession(_ session: Session) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
            saveSessions()
        }
    }

    /// Add tab to session.
    func addTab(to sessionId: UUID, tab: TabInfo) {
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].tabs.append(tab)
            sessions[index].lastVisited = Date()
            saveSessions()
        }
    }

    /// Remove tab from session.
    func removeTab(from sessionId: UUID, tabId: Int) {
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].tabs.removeAll { $0.id == tabId }
            saveSessions()
        }
    }

    /// Pin session.
    func pinSession(_ sessionId: UUID, pinned: Bool) {
        if let index = sessions.firstIndex(where: { $0.id == sessionId }) {
            sessions[index].isPinned = pinned
            saveSessions()
        }
    }

    // MARK: - Persistence

    private func loadSessions() {
        if let data = UserDefaults.standard.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([Session].self, from: data) {
            sessions = decoded
            currentSessionId = sessions.first?.id
        } else {
            // Create default session
            _ = createSession(title: "Default Session")
        }
    }

    private func saveSessions() {
        if let encoded = try? JSONEncoder().encode(sessions) {
            UserDefaults.standard.set(encoded, forKey: sessionsKey)
        }
    }

    // MARK: - Export/Import

    func exportSession(_ sessionId: UUID) -> Data? {
        guard let session = sessions.first(where: { $0.id == sessionId }) else { return nil }
        return try? JSONEncoder().encode(session)
    }

    func importSession(from data: Data) -> Session? {
        guard let session = try? JSONDecoder().decode(Session.self, from: data) else { return nil }
        sessions.append(session)
        saveSessions()
        return session
    }
}

/// Browser session model.
struct Session: Identifiable, Codable {
    let id: UUID
    var title: String
    var createdAt: Date
    var lastVisited: Date
    var tabs: [TabInfo]
    var isPinned: Bool

    var tabCount: Int {
        return tabs.count
    }

    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: lastVisited, relativeTo: Date())
    }
}

/// Session item for side panel.
extension Session {
    func toSessionItem() -> SessionItem {
        return SessionItem(
            id: id,
            title: title,
            url: tabs.first?.url ?? "",
            favicon: tabs.first?.favicon,
            lastVisited: lastVisited,
            tabCount: tabCount,
            isPinned: isPinned
        )
    }
}
