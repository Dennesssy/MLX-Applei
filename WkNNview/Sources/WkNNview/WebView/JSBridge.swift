import WebKit

/// JavaScript bridge for Swift ↔ Web communication.
class JSBridge {
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
        injectBridge()
    }

    /// Inject the JavaScript bridge into the page.
    private func injectBridge() {
        let js = """
        (function() {
            // WkNNview JavaScript Bridge
            window.WkNN = {
                // Send message to Swift
                send: function(name, data) {
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
                        window.webkit.messageHandlers.bridge.postMessage({ name: name, data: data });
                    } else {
                        console.log('[WkNN] Bridge not available:', name, data);
                    }
                },

                // Call Swift function and get result
                call: function(name, args) {
                    return new Promise((resolve, reject) => {
                        const callbackId = 'cb_' + Date.now() + '_' + Math.random().toString(36).substr(2, 9);

                        // Store callback
                        window.WkNN._callbacks = window.WkNN._callbacks || {};
                        window.WkNN._callbacks[callbackId] = { resolve: resolve, reject: reject };

                        // Send to Swift
                        this.send(name, { args: args, callbackId: callbackId });
                    });
                },

                // Internal callback storage
                _callbacks: {},

                // Handle Swift response
                _respond: function(callbackId, error, result) {
                    const callback = this._callbacks[callbackId];
                    if (callback) {
                        if (error) {
                            callback.reject(error);
                        } else {
                            callback.resolve(result);
                        }
                        delete this._callbacks[callbackId];
                    }
                },

                // Events
                onReady: function(callback) {
                    document.addEventListener('DOMContentLoaded', function() {
                        callback();
                        window.WkNN.send('onPageReady', { url: window.location.href });
                    });
                },

                // Search integration
                search: function(query) {
                    this.send('onSearch', query);
                }
            };

            // Auto-initialize
            window.WkNN.onReady(function() {
                console.log('[WkNN] Bridge initialized');
            });
        })();
        """

        webView?.evaluateJavaScript(js)
    }

    /// Call JavaScript function from Swift.
    func callJS(function: String, args: [Any]? = nil) async -> Any? {
        let jsArgs = args?.map { String(describing: $0) }.joined(separator: ", ") ?? ""
        let js = "window.WkNN.\(function)(\(jsArgs))"

        do {
            return try await webView?.evaluateJavaScript(js)
        } catch {
            print("[JSBridge] Call failed: \(error)")
            return nil
        }
    }

    /// Inject custom JavaScript into the page.
    func inject(_ js: String) async {
        await webView?.evaluateJavaScript(js)
    }

    /// Get current page URL.
    func getCurrentURL() -> URL? {
        return webView?.url
    }

    /// Get page title.
    func getTitle() -> String? {
        return webView?.title
    }

    /// Take a screenshot of the current page.
    func takeScreenshot() async -> NSImage? {
        return await withCheckedContinuation { continuation in
            webView?.takeSnapshot(with: nil) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// Scroll the page.
    func scroll(to point: CGPoint) async {
        let js = "window.scrollTo(\(point.x), \(point.y))"
        await inject(js)
    }

    /// Scroll up.
    func scrollUp() async {
        await scroll(to: CGPoint(x: 0, y: -window.innerHeight))
    }

    /// Scroll down.
    func scrollDown() async {
        await scroll(to: CGPoint(x: 0, y: window.innerHeight))
    }
}
