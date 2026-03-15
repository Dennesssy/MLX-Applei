import WebKit
import Vision

/// Enhanced WKWebView with automation, streams, and AI integration.
class WkNNWebView: WKWebView {
    private var webAPIBridge: WebAPIBridge?
    private var ocr: VisionOCR?
    private var loginAPI: LoginStatusAPI?
    private var inspectorPanel: InspectorPanel?

    var onNavigationStart: ((URL?) -> Void)?
    var onNavigationEnd: ((URL?) -> Void)?
    var onContentReady: (() -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        setupWebView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    convenience init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlinePredictions = true

        // Enable media types
        configuration.mediaTypesRequiringUserActionForPlayback = []

        self.init(frame: .zero, configuration: configuration)
    }

    private func setupWebView() {
        navigationDelegate = self
        uiDelegate = self

        // Setup bridges
        webAPIBridge = WebAPIBridge(webView: self)
        ocr = VisionOCR()
        loginAPI = LoginStatusAPI(webView: self)

        setupMessageHandlers()
    }

    private func setupMessageHandlers() {
        // Storage API
        configuration.userContentController.add(
            ScriptMessageHandler { [weak self] message in
                self?.handleStorageMessage(message)
            },
            name: "storage"
        )

        // Stream API
        configuration.userContentController.add(
            ScriptMessageHandler { [weak self] message in
                guard let body = message.body as? [String: Any] else { return }
                self?.webAPIBridge?.handleStreamMessage(body)
            },
            name: "stream"
        )

        // Broadcast API
        configuration.userContentController.add(
            ScriptMessageHandler { [weak self] message in
                guard let body = message.body as? [String: Any] else { return }
                self?.webAPIBridge?.handleBroadcastMessage(body)
            },
            name: "broadcast"
        )

        // Inspector
        configuration.userContentController.add(
            ScriptMessageHandler { [weak self] _ in
                self?.inspectorPanel?.toggle()
            },
            name: "inspector"
        )
    }

    // MARK: - Storage Handling

    private func handleStorageMessage(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              let action = body["action"] as? String,
              let domain = body["domain"] as? String else {
            return
        }

        let key = body["key"] as? String ?? ""
        let value = body["value"] as? String ?? ""

        switch type {
        case "localStorage":
            handleLocalStorage(action: action, domain: domain, key: key, value: value)
        case "sessionStorage":
            handleSessionStorage(action: action, domain: domain, key: key, value: value)
        default:
            break
        }
    }

    private func handleLocalStorage(action: String, domain: String, key: String, value: String) {
        // Implementation would use StorageAPI actor
        switch action {
        case "getItem":
            // Return stored value
            break
        case "setItem":
            // Store value
            break
        case "removeItem":
            // Remove value
            break
        case "clear":
            // Clear all
            break
        default:
            break
        }
    }

    private func handleSessionStorage(action: String, domain: String, key: String, value: String) {
        // Session storage is temporary
    }

    // MARK: - Navigation

    func loadSearch(query: String) {
        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let url = URL(string: "https://www.google.com/search?q=\(encodedQuery)")!
        load(URLRequest(url: url))
    }

    // MARK: - OCR

    func performOCR() async throws -> String {
        guard let ocr = ocr else {
            throw NSError(domain: "OCR", code: -1, userInfo: [NSLocalizedDescriptionKey: "OCR not initialized"])
        }
        return try await ocr.ocrWebView(self)
    }

    // MARK: - JavaScript

    func injectJavaScript(_ js: String) async throws {
        try await evaluateJavaScript(js)
    }

    func injectCSS(_ css: String) async throws {
        let js = """
        (function() {
            const style = document.createElement('style');
            style.textContent = `\(css)`;
            document.head.appendChild(style);
        })();
        """
        try await evaluateJavaScript(js)
    }

    // MARK: - Login Status

    func setupLoginStatus() async {
        await loginAPI?.injectPolyfill()
    }

    func signalLogin() async {
        await loginAPI?.login()
    }

    func signalLogout() async {
        await loginAPI?.logout()
    }

    // MARK: - Developer Tools

    func showInspector() {
        inspectorPanel?.show()
    }

    func hideInspector() {
        inspectorPanel?.hide()
    }

    func toggleInspector() {
        inspectorPanel?.toggle()
    }

    // MARK: - Performance

    func setZoomLevel(_ level: CGFloat) {
        let js = "document.body.style.zoom = '\(level)'"
        evaluateJavaScript(js)
    }

    func resetZoom() {
        setZoomLevel(1.0)
    }
}

extension WkNNWebView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        onNavigationStart?(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onNavigationEnd?(webView.url)

        // Inject polyfills after page loads
        Task {
            await setupLoginStatus()
            webAPIBridge?.injectIntersectionObserver()
            webAPIBridge?.injectPerformanceAPI()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("Navigation failed: \(error)")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Handle external links
        if navigationAction.navigationType == .linkActivated {
            if let url = navigationAction.request.url,
               url.scheme != "http" && url.scheme != "https" {
                // Open external
                return .cancel
            }
        }
        return .allow
    }
}

extension WkNNWebView: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Open new windows in same webview
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        // Handle JavaScript alerts
        print("JS Alert: \(message)")
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        // Handle JavaScript confirms
        return true
    }
}

/// Script message handler wrapper.
class ScriptMessageHandler: NSObject, WKScriptMessageHandler {
    let handler: (WKScriptMessage) -> Void

    init(handler: @escaping (WKScriptMessage) -> Void, name: String = "default") {
        self.handler = handler
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        handler(message)
    }
}
