import WebKit
import AppKit

/// WebKit inspector and developer tools panel.
class InspectorPanel: NSView {
    private let webView: WKWebView
    private let tabView: NSTabView
    private let closeButton: NSButton
    private var consoleView: ConsoleView!
    private var networkView: NetworkView!
    private var elementsView: ElementsView!
    private var storageView: StorageView!

    var onClose: (() -> Void)?

    init(webView: WKWebView) {
        self.webView = webView
        tabView = NSTabView()
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")!, target: nil, action: nil)

        super.init(frame: .zero)
        setupPanel()
        setupWebViewInspection()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupPanel() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor

        // Close button
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.contentTintColor = .labelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)

        // Tab view
        tabView.tabStyle = .unified
        tabView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabView)

        // Create tab contents
        setupTabs()

        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24),

            tabView.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 4),
            tabView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func setupTabs() {
        // Console tab
        consoleView = ConsoleView(webView: webView)
        let consoleTab = NSTabViewItem(identifier: "console")
        consoleTab.label = "Console"
        consoleTab.view = consoleView
        tabView.addTabViewItem(consoleTab)

        // Network tab
        networkView = NetworkView()
        let networkTab = NSTabViewItem(identifier: "network")
        networkTab.label = "Network"
        networkTab.view = networkView
        tabView.addTabViewItem(networkTab)

        // Elements tab
        elementsView = ElementsView(webView: webView)
        let elementsTab = NSTabViewItem(identifier: "elements")
        elementsTab.label = "Elements"
        elementsTab.view = elementsView
        tabView.addTabViewItem(elementsTab)

        // Storage tab
        storageView = StorageView()
        let storageTab = NSTabViewItem(identifier: "storage")
        storageTab.label = "Storage"
        storageTab.view = storageView
        tabView.addTabViewItem(storageTab)
    }

    private func setupWebViewInspection() {
        // Enable WebKit inspection
        if #available(macOS 15.0, *) {
            webView.configuration.preferences.isWebInspectorEnabled = true
        }

        // Setup message handlers for custom inspection
        webView.configuration.userContentController.add(
            ScriptMessageHandler { [weak self] message in
                self?.handleWebMessage(message)
            },
            name: "inspector"
        )
    }

    private func handleWebMessage(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }

        switch type {
        case "console":
            consoleView.addMessage(body)
        case "network":
            networkView.addEntry(body)
        default:
            break
        }
    }

    @objc private func closeClicked() {
        onClose?()
    }

    // MARK: - Panel Control

    func show() {
        isHidden = false
        SpringAnimation.fadeIn(self)
    }

    func hide() {
        SpringAnimation.fadeOut(self) { [weak self] in
            self?.isHidden = true
        }
    }

    func toggle() {
        if isHidden {
            show()
        } else {
            hide()
        }
    }
}

/// Console log view.
class ConsoleView: NSView {
    private let scrollView: NSScrollView
    private let textView: NSTextView
    private let toolbar: NSToolbar
    private var messages: [ConsoleMessage] = []

    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        scrollView = NSScrollView()
        textView = NSTextView()
        toolbar = NSToolbar()

        super.init(frame: .zero)
        self.webView = webView
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        // Toolbar
        toolbar.showsBaselineSeparator = false
        toolbar.displayMode = .iconOnly
        toolbar.sizeMode = .small

        // Text view (console output)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = .clear
        textView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textContainer?.lineBreakMode = .byWordWrapping

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Inject console script
        injectConsoleScript()
    }

    private func injectConsoleScript() {
        let js = """
        (function() {
            // Override console methods
            const originalLog = console.log;
            const originalError = console.error;
            const originalWarn = console.warn;
            const originalInfo = console.info;

            function sendToInspector(type, args) {
                const message = {
                    type: 'console',
                    level: type,
                    args: args.map(String),
                    timestamp: Date.now(),
                    stack: new Error().stack
                };
                window.webkit.messageHandlers.inspector.postMessage(message);
            }

            console.log = function(...args) {
                sendToInspector('log', args);
                originalLog.apply(console, args);
            };

            console.error = function(...args) {
                sendToInspector('error', args);
                originalError.apply(console, args);
            };

            console.warn = function(...args) {
                sendToInspector('warn', args);
                originalWarn.apply(console, args);
            };

            console.info = function(...args) {
                sendToInspector('info', args);
                originalInfo.apply(console, args);
            };

            // Capture errors
            window.addEventListener('error', function(e) {
                window.webkit.messageHandlers.inspector.postMessage({
                    type: 'console',
                    level: 'error',
                    args: [e.message],
                    timestamp: Date.now(),
                    stack: e.error?.stack
                });
            });
        })();
        """
        webView?.evaluateJavaScript(js)
    }

    func addMessage(_ data: [String: Any]) {
        let message = ConsoleMessage(from: data)
        messages.append(message)

        let attributedString = formatMessage(message)
        textView.textStorage?.append(attributedString)

        // Scroll to bottom
        textView.scrollToEndOfDocument(nil)
    }

    private func formatMessage(_ message: ConsoleMessage) -> NSAttributedString {
        let color: NSColor
        switch message.level {
        case "error":
            color = .systemRed
        case "warn":
            color = .systemOrange
        case "info":
            color = .systemBlue
        default:
            color = .labelColor
        }

        let timestamp = DateFormatter.localizedString(from: message.timestamp, dateStyle: .none, timeStyle: .medium)

        let fullString = NSMutableAttributedString()

        // Timestamp
        let timestampAttr = NSAttributedString(
            string: "[\(timestamp)] ",
            attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)]
        )
        fullString.append(timestampAttr)

        // Message
        let messageAttr = NSAttributedString(
            string: message.args.joined(separator: " ") + "\n",
            attributes: [.foregroundColor: color, .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)]
        )
        fullString.append(messageAttr)

        return fullString
    }

    func clear() {
        messages.removeAll()
        textView.string = ""
    }
}

/// Console message model.
struct ConsoleMessage {
    let level: String
    let args: [String]
    let timestamp: Date
    let stack: String?

    init(from data: [String: Any]) {
        self.level = data["level"] as? String ?? "log"
        self.args = data["args"] as? [String] ?? []

        if let timestamp = data["timestamp"] as? TimeInterval {
            self.timestamp = Date(timeIntervalSince1970: timestamp / 1000)
        } else {
            self.timestamp = Date()
        }

        self.stack = data["stack"] as? String
    }
}

/// Network request view.
class NetworkView: NSView {
    private let tableView: NSTableView
    private var entries: [NetworkEntry] = []

    init() {
        tableView = NSTableView()
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        // Table columns
        let methodColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("method"))
        methodColumn.title = "Method"
        methodColumn.width = 80

        let urlColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("url"))
        urlColumn.title = "URL"
        urlColumn.width = 300

        let statusColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        statusColumn.title = "Status"
        statusColumn.width = 60

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "Size"
        sizeColumn.width = 80

        let timeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("time"))
        timeColumn.title = "Time"
        timeColumn.width = 80

        tableView.addTableColumn(methodColumn)
        tableView.addTableColumn(urlColumn)
        tableView.addTableColumn(statusColumn)
        tableView.addTableColumn(sizeColumn)
        tableView.addTableColumn(timeColumn)

        tableView.headerView = NSTableHeaderScrollView()
        tableView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: topAnchor),
            tableView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    func addEntry(_ data: [String: Any]) {
        let entry = NetworkEntry(from: data)
        entries.append(entry)
        tableView.reloadData()
    }
}

struct NetworkEntry {
    let method: String
    let url: String
    let status: Int
    let size: Int
    let duration: TimeInterval

    init(from data: [String: Any]) {
        self.method = data["method"] as? String ?? "GET"
        self.url = data["url"] as? String ?? ""
        self.status = data["status"] as? Int ?? 0
        self.size = data["size"] as? Int ?? 0
        self.duration = data["duration"] as? TimeInterval ?? 0
    }
}

/// DOM elements view.
class ElementsView: NSView {
    private let outlineView: NSOutlineView
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        outlineView = NSOutlineView()
        super.init(frame: .zero)
        self.webView = webView
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        outlineView.headerView = nil
        outlineView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(outlineView)

        NSLayoutConstraint.activate([
            outlineView.topAnchor.constraint(equalTo: topAnchor),
            outlineView.leadingAnchor.constraint(equalTo: leadingAnchor),
            outlineView.trailingAnchor.constraint(equalTo: trailingAnchor),
            outlineView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Load DOM tree
        loadDOMTree()
    }

    private func loadDOMTree() {
        let js = """
        (function() {
            function getElementTree(element, depth) {
                if (depth > 3) return null;

                return {
                    tagName: element.tagName.toLowerCase(),
                    id: element.id || '',
                    className: element.className || '',
                    children: Array.from(element.children).map(child => getElementTree(child, depth + 1))
                };
            }

            return getElementTree(document.documentElement, 0);
        })();
        """

        webView?.evaluateJavaScript(js) { [weak self] result, _ in
            if let tree = result as? [String: Any] {
                // Build outline view from tree
                self?.buildOutlineView(tree)
            }
        }
    }

    private func buildOutlineView(_ tree: [String: Any]) {
        // Implementation for building DOM tree outline
    }
}

/// Storage view.
class StorageView: NSView {
    private let tabView: NSTabView

    init() {
        tabView = NSTabView()
        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor

        tabView.tabStyle = .unified
        tabView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabView)

        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: topAnchor),
            tabView.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabView.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
