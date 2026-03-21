@preconcurrency import NIO
@preconcurrency import NIOHTTP1
import MLXLMCommon
import Foundation

/// HTTP server that lazily loads models on demand (Ollama-style lifecycle)
class AppleIServer: @unchecked Sendable {
    let port: Int
    let group: MultiThreadedEventLoopGroup

    /// Model pool for caching and warmup
    private let modelPool: ModelPool

    /// Models to warm on startup
    private let warmModels: [(name: String, path: String)]

    init(port: Int = 11007, warmModels: [String] = []) throws {
        self.port = port
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: System.coreCount)
        self.modelPool = ModelPool(maxCachedModels: 3)
        self.warmModels = warmModels.compactMap { name in
            guard let path = ModelManager.resolvePath(for: name) else {
                print("⚠️ Model '\(name)' not found, skipping")
                return nil
            }
            return (name, path)
        }
    }

    /// Warm up pre-configured models before server starts accepting requests
    func warmup() async {
        await modelPool.warmup(models: warmModels)
    }

    func start() async throws {
        let server = self
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(HTTPHandler(server: server))
                }
            }

        let channel = try await bootstrap.bind(host: "127.0.0.1", port: self.port).get()
        print("Server ready on http://127.0.0.1:\(self.port)")
        try await channel.closeFuture.get()
    }

    /// Get or create an engine for the given model name. Uses model pool.
    func engine(for modelName: String) async throws -> InferenceEngine {
        try await modelPool.get(modelName: modelName)
    }

    /// CloudKit config (optional)
    var cloudKitConfig: CloudKitHandler.Config?

    /// List currently loaded models
    func loadedModels() async -> [String] {
        await modelPool.loadedModels()
    }
}

enum ServerError: Error, LocalizedError {
    case modelNotFound(String)
    case invalidRequest(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let name): return "Model '\(name)' not found"
        case .invalidRequest(let reason): return "Invalid request: \(reason)"
        }
    }
}

// MARK: - HTTP Handler

class HTTPHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    var request: HTTPRequestHead?
    var requestBody: ByteBuffer?
    let server: AppleIServer

    init(server: AppleIServer) {
        self.server = server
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
            dispatch(context: context)
        }
    }

    // MARK: - Route Dispatch

    private func dispatch(context: ChannelHandlerContext) {
        guard let req = request else { return }

        switch (req.method, req.uri) {
        case (.GET, "/health"):
            sendJSON(context, data: try? jsonEncoder.encode(["status": "ok"]))

        case (.POST, "/api/generate"):
            handleGenerate(context: context)

        case (.POST, "/api/chat"):
            handleChat(context: context)

        case (.GET, "/api/tags"):
            handleTags(context: context)

        case (.POST, "/api/show"):
            handleShow(context: context)

        case (.GET, "/api/ps"):
            Task { await handlePs(context: context) }

        case (.GET, "/api/version"):
            sendJSON(context, data: try? jsonEncoder.encode(["version": "0.1.0"]))

        // OpenAI-compatible endpoints (for pi, LM Studio, etc.)
        case (.GET, "/v1/models"):
            handleOpenAIModels(context: context)

        case (.POST, "/v1/chat/completions"):
            handleOpenAIChat(context: context)

        default:
            sendError(context, status: .notFound, message: "not found")
        }
    }

    // MARK: - /api/generate (streaming)

    private func handleGenerate(context: ChannelHandlerContext) {
        guard let body = requestBody,
              let req = decodeBody(GenerateRequest.self, from: body) else {
            sendError(context, status: .badRequest, message: "invalid request body")
            return
        }

        let server = self.server
        let wantsStream = req.stream ?? true
        let modelName = req.model
        let temperature = req.temperature ?? 0.6
        let maxTokens = req.maxTokens ?? 256

        Task {
            do {
                let engine = try await server.engine(for: modelName)
                let stream = try await engine.generateStream(
                    prompt: req.prompt,
                    maxTokens: maxTokens,
                    temperature: temperature
                )

                if wantsStream {
                    // Start chunked response
                    context.eventLoop.execute {
                        self.sendChunkedHead(context)
                    }

                    var evalCount = 0
                    for await generation in stream {
                        switch generation {
                        case .chunk(let text):
                            evalCount += 1
                            let chunk = GenerateResponse(
                                model: modelName,
                                createdAt: ollamaTimestamp(),
                                response: text,
                                done: false
                            )
                            if let data = encodeChunk(chunk) {
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: data)
                                }
                            }
                        case .info(let info):
                            let final = GenerateResponse(
                                model: modelName,
                                createdAt: ollamaTimestamp(),
                                response: "",
                                done: true,
                                totalDuration: Int64(info.promptTime * 1e9 + info.generateTime * 1e9),
                                loadDuration: await engine.loadDurationNs,
                                promptEvalCount: info.promptTokenCount,
                                promptEvalDuration: Int64(info.promptTime * 1e9),
                                evalCount: info.generationTokenCount,
                                evalDuration: Int64(info.generateTime * 1e9)
                            )
                            if let data = encodeChunk(final) {
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: data)
                                }
                            }
                        case .toolCall:
                            break
                        }
                    }

                    context.eventLoop.execute {
                        self.sendChunkedEnd(context)
                    }
                } else {
                    // Non-streaming: collect full response
                    var fullText = ""
                    var completionInfo: GenerateCompletionInfo?
                    for await generation in stream {
                        switch generation {
                        case .chunk(let text): fullText += text
                        case .info(let info): completionInfo = info
                        case .toolCall: break
                        }
                    }

                    let resp = GenerateResponse(
                        model: modelName,
                        createdAt: ollamaTimestamp(),
                        response: fullText,
                        done: true,
                        totalDuration: completionInfo.map { Int64(($0.promptTime + $0.generateTime) * 1e9) },
                        loadDuration: await engine.loadDurationNs,
                        promptEvalCount: completionInfo?.promptTokenCount,
                        promptEvalDuration: completionInfo.map { Int64($0.promptTime * 1e9) },
                        evalCount: completionInfo?.generationTokenCount,
                        evalDuration: completionInfo.map { Int64($0.generateTime * 1e9) }
                    )
                    let data = try? jsonEncoder.encode(resp)
                    context.eventLoop.execute {
                        self.sendJSON(context, data: data)
                    }
                }
            } catch {
                context.eventLoop.execute {
                    self.sendError(context, status: .internalServerError, message: "\(error)")
                }
            }
        }
    }

    // MARK: - /api/chat (streaming)

    private func handleChat(context: ChannelHandlerContext) {
        guard let body = requestBody,
              let req = decodeBody(ChatRequest.self, from: body) else {
            sendError(context, status: .badRequest, message: "invalid request body")
            return
        }

        let server = self.server
        let wantsStream = req.stream ?? true
        let modelName = req.model
        let temperature = req.temperature ?? 0.6
        let maxTokens = req.maxTokens ?? 256

        // Build the prompt from messages (use last user message)
        let lastUserMessage = req.messages.last(where: { $0.role == "user" })?.content ?? ""

        Task {
            do {
                let engine = try await server.engine(for: modelName)
                let stream = try await engine.chatStream(
                    prompt: lastUserMessage,
                    temperature: temperature,
                    maxTokens: maxTokens
                )

                if wantsStream {
                    context.eventLoop.execute { self.sendChunkedHead(context) }

                    for try await generation in stream {
                        switch generation {
                        case .chunk(let text):
                            let chunk = ChatResponse(
                                model: modelName,
                                createdAt: ollamaTimestamp(),
                                message: ChatMessage(role: "assistant", content: text),
                                done: false
                            )
                            if let data = encodeChunk(chunk) {
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: data)
                                }
                            }
                        case .info(let info):
                            let final = ChatResponse(
                                model: modelName,
                                createdAt: ollamaTimestamp(),
                                message: ChatMessage(role: "assistant", content: ""),
                                done: true,
                                totalDuration: Int64((info.promptTime + info.generateTime) * 1e9),
                                loadDuration: await engine.loadDurationNs,
                                promptEvalCount: info.promptTokenCount,
                                promptEvalDuration: Int64(info.promptTime * 1e9),
                                evalCount: info.generationTokenCount,
                                evalDuration: Int64(info.generateTime * 1e9)
                            )
                            if let data = encodeChunk(final) {
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: data)
                                }
                            }
                        case .toolCall:
                            break
                        }
                    }

                    context.eventLoop.execute { self.sendChunkedEnd(context) }
                } else {
                    var fullText = ""
                    var completionInfo: GenerateCompletionInfo?
                    for try await generation in stream {
                        switch generation {
                        case .chunk(let text): fullText += text
                        case .info(let info): completionInfo = info
                        case .toolCall: break
                        }
                    }

                    let resp = ChatResponse(
                        model: modelName,
                        createdAt: ollamaTimestamp(),
                        message: ChatMessage(role: "assistant", content: fullText),
                        done: true,
                        totalDuration: completionInfo.map { Int64(($0.promptTime + $0.generateTime) * 1e9) },
                        loadDuration: await engine.loadDurationNs,
                        promptEvalCount: completionInfo?.promptTokenCount,
                        promptEvalDuration: completionInfo.map { Int64($0.promptTime * 1e9) },
                        evalCount: completionInfo?.generationTokenCount,
                        evalDuration: completionInfo.map { Int64($0.generateTime * 1e9) }
                    )
                    let data = try? jsonEncoder.encode(resp)
                    context.eventLoop.execute {
                        self.sendJSON(context, data: data)
                    }
                }
            } catch {
                context.eventLoop.execute {
                    self.sendError(context, status: .internalServerError, message: "\(error)")
                }
            }
        }
    }

    // MARK: - /api/tags

    private func handleTags(context: ChannelHandlerContext) {
        let registry = ModelManager.loadRegistry()
        let tags = registry.map { ModelManager.toModelTag($0) }
        let resp = TagsResponse(models: tags)
        sendJSON(context, data: try? jsonEncoder.encode(resp))
    }

    // MARK: - /api/show

    private func handleShow(context: ChannelHandlerContext) {
        struct ShowRequest: Codable { let name: String }
        guard let body = requestBody,
              let req = decodeBody(ShowRequest.self, from: body) else {
            sendError(context, status: .badRequest, message: "missing 'name' field")
            return
        }

        guard let entry = ModelManager.modelInfo(for: req.name) else {
            sendError(context, status: .notFound, message: "model '\(req.name)' not found")
            return
        }

        let resp = ShowResponse(
            name: entry.name,
            modifiedAt: entry.modifiedAt,
            size: entry.size,
            digest: entry.digest,
            details: ModelDetails(
                format: entry.format,
                family: entry.family,
                parameterSize: entry.parameterSize,
                quantizationLevel: entry.quantizationLevel
            ),
            modelfile: "FROM \(entry.path)",
            parameters: "temperature 0.6"
        )
        sendJSON(context, data: try? jsonEncoder.encode(resp))
    }

    // MARK: - /api/ps

    private func handlePs(context: ChannelHandlerContext) async {
        let loaded = await server.loadedModels()
        let models: [RunningModel] = loaded.compactMap { name in
            guard let entry = ModelManager.modelInfo(for: name) else { return nil }
            return RunningModel(
                name: "\(name):latest",
                model: name,
                size: entry.size,
                digest: entry.digest,
                details: ModelDetails(
                    format: entry.format,
                    family: entry.family,
                    parameterSize: entry.parameterSize,
                    quantizationLevel: entry.quantizationLevel
                ),
                expiresAt: ollamaTimestamp(),
                sizeVram: entry.size
            )
        }
        let resp = PsResponse(models: models)
        sendJSON(context, data: try? jsonEncoder.encode(resp))
    }

    // MARK: - /v1/models (OpenAI compat)

    private func handleOpenAIModels(context: ChannelHandlerContext) {
        let registry = ModelManager.loadRegistry()
        struct OAIModel: Encodable {
            let id: String
            let object: String = "model"
            let created: Int = 0
            let owned_by: String = "applei"
        }
        struct OAIModelList: Encodable {
            let object: String = "list"
            let data: [OAIModel]
        }
        let data = OAIModelList(data: registry.map { OAIModel(id: $0.name) })
        sendJSON(context, data: try? jsonEncoder.encode(data))
    }

    // MARK: - /v1/chat/completions (OpenAI compat)

    private func handleOpenAIChat(context: ChannelHandlerContext) {
        struct OAIMessage: Codable { let role: String; let content: String }
        struct OAIRequest: Codable {
            let model: String
            let messages: [OAIMessage]
            let stream: Bool?
            let max_tokens: Int?
            let temperature: Float?
        }

        guard let body = requestBody,
              let req = decodeBody(OAIRequest.self, from: body) else {
            sendError(context, status: .badRequest, message: "invalid request body")
            return
        }

        let server = self.server
        let wantsStream = req.stream ?? true
        let modelName = req.model
        let temperature = req.temperature ?? 0.6
        let maxTokens = req.max_tokens ?? 256
        let lastUserMessage = req.messages.last(where: { $0.role == "user" })?.content ?? ""
        let requestId = "chatcmpl-\(UUID().uuidString)"
        let created = Int(Date().timeIntervalSince1970)

        Task {
            do {
                let engine = try await server.engine(for: modelName)
                let stream = try await engine.chatStream(
                    prompt: lastUserMessage,
                    temperature: temperature,
                    maxTokens: maxTokens
                )

                if wantsStream {
                    var sseHeaders = HTTPHeaders()
                    sseHeaders.add(name: "content-type", value: "text/event-stream")
                    sseHeaders.add(name: "cache-control", value: "no-cache")
                    sseHeaders.add(name: "transfer-encoding", value: "chunked")
                    let head = HTTPResponseHead(version: .http1_1, status: .ok, headers: sseHeaders)
                    context.eventLoop.execute {
                        context.write(self.wrapOutboundOut(.head(head)), promise: nil)
                        context.flush()
                    }

                    for try await generation in stream {
                        switch generation {
                        case .chunk(let text):
                            let chunk: [String: Any] = [
                                "id": requestId,
                                "object": "chat.completion.chunk",
                                "created": created,
                                "model": modelName,
                                "choices": [["index": 0, "delta": ["content": text], "finish_reason": NSNull()]]
                            ]
                            if let data = try? JSONSerialization.data(withJSONObject: chunk) {
                                let sse = "data: \(String(data: data, encoding: .utf8)!)\n\n"
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: Data(sse.utf8))
                                }
                            }
                        case .info:
                            let doneChunk: [String: Any] = [
                                "id": requestId,
                                "object": "chat.completion.chunk",
                                "created": created,
                                "model": modelName,
                                "choices": [["index": 0, "delta": [:], "finish_reason": "stop"]]
                            ]
                            if let data = try? JSONSerialization.data(withJSONObject: doneChunk) {
                                let sse = "data: \(String(data: data, encoding: .utf8)!)\n\ndata: [DONE]\n\n"
                                context.eventLoop.execute {
                                    self.sendChunkedBody(context, data: Data(sse.utf8))
                                }
                            }
                        case .toolCall:
                            break
                        }
                    }
                    context.eventLoop.execute { self.sendChunkedEnd(context) }

                } else {
                    var fullText = ""
                    for try await generation in stream {
                        if case .chunk(let text) = generation { fullText += text }
                    }
                    let resp: [String: Any] = [
                        "id": requestId,
                        "object": "chat.completion",
                        "created": created,
                        "model": modelName,
                        "choices": [[
                            "index": 0,
                            "message": ["role": "assistant", "content": fullText],
                            "finish_reason": "stop"
                        ]],
                        "usage": ["prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0]
                    ]
                    let data = try? JSONSerialization.data(withJSONObject: resp)
                    context.eventLoop.execute { self.sendJSON(context, data: data) }
                }
            } catch {
                context.eventLoop.execute {
                    self.sendError(context, status: .internalServerError, message: "\(error)")
                }
            }
        }
    }

    // MARK: - Response Helpers

    private func decodeBody<T: Decodable>(_ type: T.Type, from buffer: ByteBuffer) -> T? {
        var buf = buffer
        guard let bytes = buf.readBytes(length: buf.readableBytes) else { return nil }
        return try? JSONDecoder().decode(type, from: Data(bytes))
    }

    /// Send a single JSON response with Content-Length
    private func sendJSON(_ context: ChannelHandlerContext, data: Data?, status: HTTPResponseStatus = .ok) {
        let bytes = data ?? Data("{}".utf8)
        var headers = HTTPHeaders()
        headers.add(name: "content-type", value: "application/json")
        headers.add(name: "content-length", value: String(bytes.count))

        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)

        var buffer = context.channel.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        context.write(wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        context.write(wrapOutboundOut(.end(nil)), promise: nil)
        context.flush()
    }

    private func sendError(_ context: ChannelHandlerContext, status: HTTPResponseStatus, message: String) {
        struct ErrorBody: Encodable { let error: String }
        let data = try? jsonEncoder.encode(ErrorBody(error: message))
        sendJSON(context, data: data, status: status)
    }

    /// Begin chunked Transfer-Encoding response (for streaming)
    private func sendChunkedHead(_ context: ChannelHandlerContext) {
        var headers = HTTPHeaders()
        headers.add(name: "content-type", value: "application/x-ndjson")
        headers.add(name: "transfer-encoding", value: "chunked")
        let head = HTTPResponseHead(version: .http1_1, status: .ok, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        context.flush()
    }

    /// Write a chunk of data in the streaming response
    private func sendChunkedBody(_ context: ChannelHandlerContext, data: Data) {
        var buffer = context.channel.allocator.buffer(capacity: data.count)
        buffer.writeBytes(data)
        context.write(wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        context.flush()
    }

    /// End the chunked response
    private func sendChunkedEnd(_ context: ChannelHandlerContext) {
        context.write(wrapOutboundOut(.end(nil)), promise: nil)
        context.flush()
    }
}
