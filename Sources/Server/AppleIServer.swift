@preconcurrency import NIO
@preconcurrency import NIOHTTP1
import Foundation

class AppleIServer {
    let port: Int
    let group: MultiThreadedEventLoopGroup
    let engine: InferenceEngine
    let modelName: String

    init(port: Int = 11007, modelPath: String? = nil, modelName: String = "llama") throws {
        self.port = port
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: 4)
        self.modelName = modelName

        let path = modelPath ?? "/Users/denn/ML/llama-3.2-1b-4bit"
        self.engine = InferenceEngine(modelPath: path)
    }

    func start() async throws {
        print("Loading model...")
        try await engine.loadModel()
        print("Model loaded. Starting HTTP server...")

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(HTTPHandler(engine: self.engine, modelName: self.modelName))
                }
            }

        let channel = try await bootstrap.bind(host: "127.0.0.1", port: self.port).get()
        print("Server ready on http://127.0.0.1:\(self.port)")
        try await channel.closeFuture.get()
    }
}

class HTTPHandler: ChannelInboundHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    var request: HTTPRequestHead?
    var requestBody: ByteBuffer?
    let engine: InferenceEngine
    let modelName: String

    init(engine: InferenceEngine, modelName: String) {
        self.engine = engine
        self.modelName = modelName
    }

    private func iso8601Timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)

        switch part {
        case .head(let head):
            request = head
            requestBody = nil
        case .body(let buffer):
            var body = requestBody ?? context.channel.allocator.buffer(capacity: 0)
            var mutableBuffer = buffer
            body.writeBuffer(&mutableBuffer)
            requestBody = body
        case .end:
            handleRequest(context: context)
        }
    }

    private func handleRequest(context: ChannelHandlerContext) {
        guard let req = request else { return }

        switch (req.method, req.uri) {
        case (.GET, "/health"):
            sendJSON(context, #"{"status":"ok"}"#)

        case (.POST, "/api/generate"):
            let body = requestBody
            Task {
                do {
                    let response = try await self.handleGenerate(body: body)
                    context.eventLoop.execute {
                        self.sendJSON(context, response)
                    }
                } catch {
                    context.eventLoop.execute {
                        self.sendJSON(context, #"{"error":"\(error)"}"#, status: .badRequest)
                    }
                }
            }

        case (.GET, "/api/tags"):
            let models = ModelManager.availableModels()
            let modelList = models.map { #"{"name":"\#($0)","model":"\#($0)","modified_at":"\#(iso8601Timestamp())","size":0,"digest":"","details":{"format":"safetensors","family":"llama","parameter_size":"1B","quantization_level":"4bit"}}"# }
            let json = #"{"models":[\#(modelList.joined(separator: ","))]}"#
            sendJSON(context, json)

        default:
            sendJSON(context, #"{"error":"not found"}"#, status: .notFound)
        }
    }

    private func handleGenerate(body: ByteBuffer?) async throws -> String {
        guard let body = body else {
            return #"{"error":"invalid request"}"#
        }
        let bodyString = String(buffer: body)
        guard let json = try? JSONSerialization.jsonObject(with: Data(bodyString.utf8)) as? [String: Any] else {
            return #"{"error":"invalid request"}"#
        }

        let prompt = json["prompt"] as? String ?? ""
        let maxTokens = json["stream"] as? Bool == true ? 128 : 256

        let response = try await engine.generate(
            prompt: prompt,
            maxTokens: maxTokens,
            temperature: 0.7
        )

        let timestamp = ISO8601DateFormatter().string(from: Date())
        let escaped = response.replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
        return #"{"model":"llama","created_at":"\#(timestamp)","response":"\#(escaped)","done":true}"#
    }

    private func sendJSON(_ context: ChannelHandlerContext, _ json: String, status: HTTPResponseStatus = .ok) {
        var headers = HTTPHeaders()
        headers.add(name: "content-type", value: "application/json")
        headers.add(name: "content-length", value: String(json.utf8.count))

        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)

        var buffer = context.channel.allocator.buffer(capacity: json.utf8.count)
        buffer.writeString(json)
        context.write(wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        context.write(wrapOutboundOut(.end(nil)), promise: nil)
        context.flush()
    }
}
