import WebKit
import Foundation

/// JavaScript bridge for ReadableStream and WritableStream APIs.
class WebAPIBridge {
    private weak var webView: WKWebView?

    init(webView: WKWebView) {
        self.webView = webView
        injectStreamsAPI()
        injectFetchAPI()
        injectBroadcastChannel()
    }

    // MARK: - Streams API

    private func injectStreamsAPI() {
        let js = """
        (function() {
            // ReadableStream polyfill/enhancement
            if (typeof window.NativeReadableStream === 'undefined') {
                window.NativeReadableStream = window.ReadableStream;
            }

            // Enhanced ReadableStream with native bridge
            window.ReadableStream = class ReadableStream {
                constructor(underlyingSource, strategy) {
                    this._controller = null;
                    this._chunks = [];
                    this._closed = false;

                    if (underlyingSource?.start) {
                        underlyingSource.start(this);
                    }
                }

                getReader() {
                    return {
                        read: async () => {
                            if (this._chunks.length > 0) {
                                return { value: this._chunks.shift(), done: false };
                            }
                            if (this._closed) {
                                return { value: undefined, done: true };
                            }
                            // Wait for more data
                            return new Promise(resolve => {
                                setTimeout(() => resolve({ value: undefined, done: false }), 10);
                            });
                        },
                        cancel: () => {
                            this._closed = true;
                        }
                    };
                }

                enqueue(chunk) {
                    this._chunks.push(chunk);
                }

                close() {
                    this._closed = true;
                }
            };

            // WritableStream
            window.WritableStream = class WritableStream {
                constructor(underlyingSink, strategy) {
                    this._writer = {
                        write: async (chunk) => {
                            if (underlyingSink?.write) {
                                await underlyingSink.write(chunk);
                            }
                            // Send to native
                            window.webkit.messageHandlers.stream.postMessage({
                                type: 'write',
                                data: chunk
                            });
                        },
                        close: async () => {
                            if (underlyingSink?.close) {
                                await underlyingSink.close();
                            }
                            window.webkit.messageHandlers.stream.postMessage({ type: 'close' });
                        },
                        abort: async (reason) => {
                            if (underlyingSink?.abort) {
                                await underlyingSink.abort(reason);
                            }
                            window.webkit.messageHandlers.stream.postMessage({ type: 'abort', reason });
                        }
                    };
                }

                getWriter() {
                    return this._writer;
                }
            };

            // TransformStream
            window.TransformStream = class TransformStream {
                constructor(transformer) {
                    this.readable = new ReadableStream({
                        start: (controller) => {
                            this._readController = controller;
                        }
                    });

                    this.writable = new WritableStream({
                        write: (chunk) => {
                            if (transformer?.transform) {
                                transformer.transform(chunk, this._readController);
                            } else {
                                this._readController.enqueue(chunk);
                            }
                        }
                    });
                }
            };

            // PipeThrough helper
            ReadableStream.prototype.pipeThrough = function(transform) {
                return this.pipeTo(transform.writable);
            };

            // PipeTo helper
            ReadableStream.prototype.pipeTo = async function(destination) {
                const reader = this.getReader();
                const writer = destination.getWriter();

                try {
                    while (true) {
                        const { value, done } = await reader.read();
                        if (done) break;
                        await writer.write(value);
                    }
                } finally {
                    reader.releaseLock();
                    writer.releaseLock();
                }
            };

            console.log('[WebAPI] Streams API initialized');
        })();
        """
        webView?.evaluateJavaScript(js)
    }

    // MARK: - Fetch API

    private func injectFetchAPI() {
        let js = """
        (function() {
            // Enhanced Fetch with streaming support
            const originalFetch = window.fetch;

            window.fetch = async function(input, init) {
                const response = await originalFetch(input, init);

                // Add streaming body
                if (response.body) {
                    response.nativeBody = response.body;
                }

                // Add convenience methods
                response.arrayBufferNative = async () => {
                    const buffer = await response.arrayBuffer();
                    window.webkit.messageHandlers.fetch.postMessage({
                        type: 'response',
                        url: response.url,
                        status: response.status,
                        size: buffer.byteLength
                    });
                    return buffer;
                };

                return response;
            };

            console.log('[WebAPI] Fetch API enhanced');
        })();
        """
        webView?.evaluateJavaScript(js)
    }

    // MARK: - BroadcastChannel API

    private func injectBroadcastChannel() {
        let js = """
        (function() {
            // BroadcastChannel for cross-tab communication
            window.BroadcastChannel = class BroadcastChannel {
                constructor(name) {
                    this.name = name;
                    this._listeners = new Map();

                    // Register with native bridge
                    window.webkit.messageHandlers.broadcast.postMessage({
                        type: 'create',
                        channel: name
                    });
                }

                postMessage(message) {
                    window.webkit.messageHandlers.broadcast.postMessage({
                        type: 'post',
                        channel: this.name,
                        message: message
                    });

                    // Also dispatch locally for same-tab
                    const event = new MessageEvent('message', { data: message });
                    this._listeners.forEach(handler => handler(event));
                }

                onmessage = null;

                addEventListener(event, handler) {
                    if (event === 'message') {
                        this._listeners.set(handler, handler);
                    }
                }

                removeEventListener(event, handler) {
                    if (event === 'message') {
                        this._listeners.delete(handler);
                    }
                }

                close() {
                    window.webkit.messageHandlers.broadcast.postMessage({
                        type: 'close',
                        channel: this.name
                    });
                    this._listeners.clear();
                }
            };

            console.log('[WebAPI] BroadcastChannel initialized');
        })();
        """
        webView?.evaluateJavaScript(js)
    }

    // MARK: - Additional Web APIs

    /// Inject IntersectionObserver API.
    func injectIntersectionObserver() {
        let js = """
        (function() {
            // IntersectionObserver for lazy loading
            if (!window.IntersectionObserver) {
                window.IntersectionObserver = class IntersectionObserver {
                    constructor(callback, options) {
                        this.callback = callback;
                        this.options = options || {};
                        this._targets = new Set();
                    }

                    observe(target) {
                        this._targets.add(target);
                    }

                    unobserve(target) {
                        this._targets.delete(target);
                    }

                    disconnect() {
                        this._targets.clear();
                    }

                    takeRecords() {
                        return [];
                    }
                };
            }

            console.log('[WebAPI] IntersectionObserver polyfilled');
        })();
        """
        webView?.evaluateJavaScript(js)
    }

    /// Inject Performance API.
    func injectPerformanceAPI() {
        let js = """
        (function() {
            // Enhanced Performance marking
            const originalPerformance = window.performance;

            if (!originalPerformance.mark) {
                originalPerformance.mark = function(name) {
                    console.log('[Performance] Mark:', name);
                };
            }

            if (!originalPerformance.measure) {
                originalPerformance.measure = function(name, startMark, endMark) {
                    console.log('[Performance] Measure:', name);
                };
            }

            // Navigation timing
            if (!originalPerformance.getEntriesByType) {
                originalPerformance.getEntriesByType = function(type) {
                    if (type === 'navigation') {
                        return [{
                            entryType: 'navigation',
                            startTime: 0,
                            duration: performance.now(),
                            domContentLoadedEventEnd: performance.now(),
                            loadEventEnd: performance.now()
                        }];
                    }
                    return [];
                };
            }

            console.log('[WebAPI] Performance API enhanced');
        })();
        """
        webView?.evaluateJavaScript(js)
    }
}

/// Handle stream messages from JavaScript.
extension WebAPIBridge {
    func handleStreamMessage(_ message: [String: Any]) {
        guard let type = message["type"] as? String else { return }

        switch type {
        case "write":
            // Handle writable stream data
            if let data = message["data"] {
                print("[Stream] Write:", data)
            }
        case "close":
            print("[Stream] Close")
        case "abort":
            if let reason = message["reason"] as? String {
                print("[Stream] Abort:", reason)
            }
        default:
            break
        }
    }

    func handleBroadcastMessage(_ message: [String: Any]) {
        guard let type = message["type"] as? String,
              let channel = message["channel"] as? String else { return }

        switch type {
        case "create":
            print("[Broadcast] Channel created:", channel)
        case "post":
            if let messageData = message["message"] {
                print("[Broadcast] Message on \(channel):", messageData)
            }
        case "close":
            print("[Broadcast] Channel closed:", channel)
        default:
            break
        }
    }
}
