import AppKit
import WkNNview

@main
struct WkNNviewApp: App {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        _ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
    }
}

private class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    var passkeyManager = PasskeyManager()
    var geminiSearch = GeminiSearch()
    var mediaSource = MediaSource.shared
    var audioSession = AudioSession.shared
    var gpuRenderer: GPURenderer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Initialize GPU renderer
        do {
            gpuRenderer = try GPURenderer()
        } catch {
            print("GPU renderer not available: \(error)")
        }

        // Create main window
        let wknnview = WkNNview()
        window = wknnview.makeWindow()
        window?.makeKeyAndOrderFront(nil)

        // Setup window content
        if let contentView = window?.contentView as? WkNNContentView {
            // Setup auth callback
            contentView.welcomeView.onAuthenticate = { [weak self] in
                Task {
                    await self?.authenticate()
                }
            }

            // Setup spotlight search callbacks
            contentView.spotlightSearch.onSearch = { [weak self] query in
                Task {
                    await self?.performSearch(query)
                }
            }

            contentView.spotlightSearch.onTextChange = { [weak self] text in
                Task {
                    await self?.updateSuggestions(text)
                }
            }

            contentView.spotlightSearch.onSuggestionSelect = { [weak self] suggestion in
                self?.handleSuggestion(suggestion)
            }

            // Setup toolbar search
            contentView.topToolbar.onSearch = { [weak self] query in
                Task {
                    await self?.performSearch(query)
                }
            }

            // Setup AI button
            contentView.aiButton.onClick = { [weak self] in
                self?.showAIAssist()
            }

            // Setup arrow buttons
            contentView.upArrow.onClick = { [weak self] in
                self?.scrollPage(up: true)
            }
            contentView.downArrow.onClick = { [weak self] in
                self?.scrollPage(up: false)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func authenticate() async {
        do {
            let success = try await passkeyManager.authenticate()

            if success {
                await MainActor.run {
                    if let contentView = window?.contentView as? WkNNContentView {
                        contentView.showSpotlightSearch()
                    }
                }
            }
        } catch {
            await MainActor.run {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    private func performSearch(_ query: String) async {
        do {
            let result = try await geminiSearch.searchWithWeb(query: query)

            await MainActor.run {
                // In a full implementation, this would load results in WKWebView
                print("Search result: \(result)")
            }
        } catch {
            await MainActor.run {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }

    private func updateSuggestions(_ text: String) async {
        guard !text.isEmpty else {
            await MainActor.run {
                if let contentView = window?.contentView as? WkNNContentView {
                    contentView.spotlightSearch.updateSuggestions([])
                }
            }
            return
        }

        // Generate suggestions (in full implementation, this would query indexes)
        let suggestions = generateSuggestions(for: text)

        await MainActor.run {
            if let contentView = window?.contentView as? WkNNContentView {
                contentView.spotlightSearch.updateSuggestions(suggestions)
            }
        }
    }

    private func generateSuggestions(for text: String) -> [Suggestion] {
        var suggestions: [Suggestion] = []

        // AI suggestion
        suggestions.append(Suggestion(
            title: "Search with Gemini AI",
            subtitle: "Ask anything...",
            icon: "sparkle",
            type: .ai
        ))

        // Web search suggestion
        suggestions.append(Suggestion(
            title: "Search Web for \"\(text)\"",
            subtitle: "Google Search",
            icon: "globe",
            type: .web
        ))

        // Media files
        for volume in mediaSource.sources {
            if volume.name.lowercased().contains(text.lowercased()) {
                suggestions.append(Suggestion(
                    title: volume.name,
                    subtitle: "Volume • \(volume.formattedAvailable) available",
                    icon: volume.icon,
                    type: .folder
                ))
            }
        }

        return suggestions
    }

    private func handleSuggestion(_ suggestion: Suggestion) {
        switch suggestion.type {
        case .ai:
            showAIAssist()
        case .web:
            performSearch(suggestion.title.replacing("Search Web for \"", with: "").replacing("\"", with: ""))
        case .folder:
            // Open volume in Finder
            if let volume = mediaSource.sources.first(where: { $0.name == suggestion.title }) {
                NSWorkspace.shared.open(URL(fileURLWithPath: volume.path))
            }
        default:
            break
        }
    }

    private func showAIAssist() {
        // Show AI assist panel
        print("Showing AI Assist")
    }

    private func scrollPage(up: Bool) {
        // Scroll the webview
        print("Scrolling \(up ? "up" : "down")")
    }
}
