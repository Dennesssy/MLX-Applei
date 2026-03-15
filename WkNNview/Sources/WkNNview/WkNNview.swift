import AppKit

/// Main entry point for WkNNview application.
/// Creates and manages the main window with floating glass toolbars.
@MainActor
public struct WkNNview {
    public init() {}

    /// Creates the main application window with all UI components.
    /// - Parameter title: The window title.
    /// - Returns: A configured NSWindow with floating toolbars and WKWebView.
    @MainActor
    public func makeWindow(title: String = "WkNNview") -> NSWindow {
        let contentRect = NSRect(x: 0, y: 0, width: 1200, height: 800)

        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.center()
        window.minSize = NSSize(width: 800, height: 600)

        // Create main content view with layered UI
        let contentView = WkNNContentView()
        window.contentView = contentView

        return window
    }
}

/// Main content view container that holds all floating UI elements.
@MainActor
private class WkNNContentView: NSView {
    private var webView: WkNNWebView!
    private var toolbar: FloatingToolbar!
    private var sidePanel: SidePanel!
    private var sidePanelConstraint: NSLayoutConstraint?
    private var inspectorPanel: InspectorPanel!
    private var upArrow: ArrowButton!
    private var downArrow: ArrowButton!
    private var aiButton: AppleIntelligenceButton!
    private var spotlightSearch: SpotlightSearch!
    private var performanceOverlay: PerformanceOverlay!

    private var isSidePanelVisible = false
    private var isInspectorVisible = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = OptimizedColors.primaryBackground.cgColor

        // WKWebView
        webView = WkNNWebView()
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)

        // Top floating toolbar with dropdown tabs
        toolbar = FloatingToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toolbar)

        // Side panel for sessions
        sidePanel = SidePanel()
        sidePanel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sidePanel)

        // Inspector panel (developer tools)
        inspectorPanel = InspectorPanel(webView: webView)
        inspectorPanel.translatesAutoresizingMaskIntoConstraints = false
        inspectorPanel.isHidden = true
        addSubview(inspectorPanel)

        // Arrow buttons
        upArrow = ArrowButton(direction: .up)
        upArrow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(upArrow)

        downArrow = ArrowButton(direction: .down)
        downArrow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(downArrow)

        // Apple Intelligence button (bottom-left)
        aiButton = AppleIntelligenceButton()
        aiButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(aiButton)

        // Spotlight search (centered, shown after auth)
        spotlightSearch = SpotlightSearch()
        spotlightSearch.translatesAutoresizingMaskIntoConstraints = false
        spotlightSearch.isHidden = true
        addSubview(spotlightSearch)

        // Performance overlay (hidden by default)
        performanceOverlay = PerformanceOverlay()
        performanceOverlay.translatesAutoresizingMaskIntoConstraints = false
        performanceOverlay.isHidden = true
        addSubview(performanceOverlay)

        setupConstraints()
        setupCallbacks()
    }

    private func setupConstraints() {
        // WebView fills content
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Top toolbar
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            toolbar.centerXAnchor.constraint(equalTo: centerXAnchor),
            toolbar.widthAnchor.constraint(equalToConstant: 700),
            toolbar.heightAnchor.constraint(equalToConstant: 44)
        ])

        // Side panel (right side, hidden by default)
        sidePanelConstraint = sidePanel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 320)
        NSLayoutConstraint.activate([
            sidePanel.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 8),
            sidePanel.bottomAnchor.constraint(equalTo: bottomAnchor),
            sidePanel.widthAnchor.constraint(equalToConstant: 320),
            sidePanelConstraint!
        ])

        // Inspector panel (bottom)
        NSLayoutConstraint.activate([
            inspectorPanel.leadingAnchor.constraint(equalTo: leadingAnchor),
            inspectorPanel.trailingAnchor.constraint(equalTo: sidePanel.leadingAnchor),
            inspectorPanel.bottomAnchor.constraint(equalTo: bottomAnchor),
            inspectorPanel.heightAnchor.constraint(equalToConstant: 300)
        ])

        // Up arrow (top-right, above toolbar)
        NSLayoutConstraint.activate([
            upArrow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            upArrow.bottomAnchor.constraint(equalTo: toolbar.topAnchor, constant: -8),
            upArrow.widthAnchor.constraint(equalToConstant: 48),
            upArrow.heightAnchor.constraint(equalToConstant: 48)
        ])

        // Down arrow (bottom-right)
        NSLayoutConstraint.activate([
            downArrow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            downArrow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            downArrow.widthAnchor.constraint(equalToConstant: 48),
            downArrow.heightAnchor.constraint(equalToConstant: 48)
        ])

        // AI button (bottom-left)
        NSLayoutConstraint.activate([
            aiButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            aiButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            aiButton.widthAnchor.constraint(equalToConstant: 56),
            aiButton.heightAnchor.constraint(equalToConstant: 56)
        ])

        // Spotlight search (centered)
        NSLayoutConstraint.activate([
            spotlightSearch.centerXAnchor.constraint(equalTo: centerXAnchor),
            spotlightSearch.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        // Performance overlay (top-left corner)
        NSLayoutConstraint.activate([
            performanceOverlay.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            performanceOverlay.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            performanceOverlay.widthAnchor.constraint(equalToConstant: 200),
            performanceOverlay.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    private func setupCallbacks() {
        // Toolbar actions
        toolbar.onSearch = { [weak self] query in
            self?.performSearch(query)
        }

        toolbar.onTabSelect = { [weak self] index in
            self?.switchToTab(index)
        }

        toolbar.onAction = { [weak self] action in
            self?.handleToolbarAction(action)
        }

        // Side panel actions
        sidePanel.onClose = { [weak self] in
            self?.toggleSidePanel()
        }

        sidePanel.onAddSession = { [weak self] in
            self?.createNewSession()
        }

        sidePanel.onSessionSelect = { [weak self] session in
            self?.loadSession(session)
        }

        // Arrow buttons
        upArrow.onClick = { [weak self] in
            self?.scrollPage(up: true)
        }

        downArrow.onClick = { [weak self] in
            self?.scrollPage(up: false)
        }

        // AI button
        aiButton.onClick = { [weak self] in
            self?.showAIAssist()
        }

        // Spotlight search
        spotlightSearch.onSearch = { [weak self] query in
            self?.performSearch(query)
        }

        spotlightSearch.onSuggestionSelect = { [weak self] suggestion in
            self?.handleSuggestion(suggestion)
        }

        // Inspector panel
        inspectorPanel.onClose = { [weak self] in
            self?.toggleInspector()
        }
    }

    // MARK: - Actions

    func showSpotlightSearch() {
        SpringAnimation.animate {
            self.spotlightSearch.isHidden = false
            self.spotlightSearch.alphaValue = 1
        }
        spotlightSearch.focus()
    }

    func toggleSidePanel() {
        isSidePanelVisible.toggle()

        if isSidePanelVisible {
            sidePanel.show()
            sidePanelConstraint?.constant = 0
        } else {
            sidePanel.hide { [weak self] in
                self?.sidePanelConstraint?.constant = 320
            }
        }

        SpringAnimation.animate {
            self.layoutSubtreeIfNeeded()
        }
    }

    func toggleInspector() {
        isInspectorVisible.toggle()
        inspectorPanel.isHidden = !isInspectorVisible

        if isInspectorVisible {
            inspectorPanel.show()
        } else {
            inspectorPanel.hide()
        }
    }

    func togglePerformanceOverlay() {
        performanceOverlay.isHidden.toggle()
    }

    private func performSearch(_ query: String) {
        // Handled by app delegate
        print("Search: \(query)")
    }

    private func switchToTab(_ index: Int) {
        print("Switch to tab: \(index)")
    }

    private func handleToolbarAction(_ action: FloatingToolbar.ToolbarAction) {
        switch action {
        case .back:
            webView.goBack()
        case .forward:
            webView.goForward()
        case .refresh:
            webView.reload()
        case .share:
            // Share action
            break
        case .addTab:
            toolbar.addTab(title: "New Tab")
        case .closeTab(let index):
            toolbar.removeTab(at: index)
        }
    }

    private func createNewSession() {
        print("Create new session")
    }

    private func loadSession(_ session: SessionItem) {
        print("Load session: \(session.title)")
    }

    private func scrollPage(up: Bool) {
        let js = up ? "window.scrollBy(0, -window.innerHeight)" : "window.scrollBy(0, window.innerHeight)"
        webView.evaluateJavaScript(js)
    }

    private func showAIAssist() {
        print("Show AI Assist")
    }

    private func handleSuggestion(_ suggestion: Suggestion) {
        print("Handle suggestion: \(suggestion.title)")
    }
}
