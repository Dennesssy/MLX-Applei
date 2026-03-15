import WebKit

/// Manages the Login Status API (https://w3c-fedid.github.io/login-status/)
/// Signals login/logout state to the browser for federated identity flows.
class LoginStatusAPI {
    enum Status: String {
        case loggedIn = "logged-in"
        case loggedOut = "logged-out"
    }

    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
    }

    /// Set the login status using the navigator.login.setStatus() API.
    func setStatus(_ status: Status) async {
        let js = "if (navigator.login) { await navigator.login.setStatus(\"\(status.rawValue)\"); }"
        await webView?.evaluateJavaScript(js)
    }

    /// Signal that the user has logged in.
    func login() async {
        await setStatus(.loggedIn)
    }

    /// Signal that the user has logged out.
    func logout() async {
        await setStatus(.loggedOut)
    }

    /// Inject the Login Status API polyfill for browsers that don't support it natively.
    func injectPolyfill() async {
        let polyfill = """
        if (!navigator.login) {
            navigator.login = {
                setStatus: async function(status) {
                    console.log('[LoginStatusAPI] Status:', status);
                    // Store in sessionStorage for persistence
                    sessionStorage.setItem('login_status', status);
                    // Dispatch custom event for listeners
                    window.dispatchEvent(new CustomEvent('loginstatuschange', { detail: { status } }));
                }
            };
        }
        """
        await webView?.evaluateJavaScript(polyfill)
    }
}

/// WKWebView extension for Login Status API integration.
extension WKWebView {
    /// Configure WebView with Login Status API support.
    func setupLoginStatusAPI() async {
        let loginAPI = LoginStatusAPI(webView: self)
        await loginAPI.injectPolyfill()
    }
}
