import NIO
import NIOHTTP1
import Foundation

actor AppleIServer {
    let port: Int
    let modelManager = ModelManager()

    init(port: Int = 11007) {
        self.port = port
    }

    func start() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 4)
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.addHTTPServerHandlers().flatMap {
                    channel.pipeline.addHandler(AppleIHTTPHandler(modelManager: self.modelManager))
                }
            }

        let channel = try await bootstrap.bind(host: "127.0.0.1", port: port).get()
        print("Server listening at http://127.0.0.1:\(port)")
        try await channel.closeFuture.get()
    }
}

class AppleIHTTPHandler: ChannelInboundHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    let modelManager: ModelManager
    var request: HTTPRequestHead?
    var body: ByteBuffer?

    init(modelManager: ModelManager) {
        self.modelManager = modelManager
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = self.unwrapInboundIn(data)

        switch part {
        case .head(let head):
            self.request = head

        case .body(var buffer):
            if self.body == nil {
                self.body = buffer
            } else {
                self.body?.writeBuffer(&buffer)
            }

        case .end:
            handleRequest(context: context)
        }
    }

    private func handleRequest(context: ChannelHandlerContext) {
        guard let request = request else { return }

        // Route: POST /api/generate
        if request.uri == "/api/generate" && request.method == .POST {
            handleGenerate(context: context)
        }
        // Route: GET /health
        else if request.uri == "/health" && request.method == .GET {
            handleHealth(context: context)
        }
        // Route: GET /v1/models
        else if request.uri == "/v1/models" && request.method == .GET {
            handleModels(context: context)
        }
    }

    private func handleGenerate(context: ChannelHandlerContext) {
        // Parse JSON: {"model": "...", "prompt": "...", "stream": false}
        // Call modelManager.run()
        // Return JSON response
        let response = "{ \"response\": \"Hello\" }"
        sendResponse(context: context, body: response)
    }

    private func handleHealth(context: ChannelHandlerContext) {
        let response = "{ \"status\": \"ok\" }"
        sendResponse(context: context, body: response)
    }

    private func handleModels(context: ChannelHandlerContext) {
        let models = try? modelManager.list()
        let response = "{ \"models\": \(models ?? []) }"
        sendResponse(context: context, body: response)
    }

    private func sendResponse(context: ChannelHandlerContext, body: String) {
        var response = HTTPResponseHead(version: .http1_1, status: .ok)
        response.headers.add(name: "content-type", value: "application/json")
        response.headers.add(name: "content-length", value: String(body.utf8.count))

        context.write(self.wrapOutboundOut(.head(response)), promise: nil)

        var buffer = context.channel.allocator.buffer(capacity: body.utf8.count)
        buffer.writeString(body)
        context.write(self.wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        context.write(self.wrapOutboundOut(.end(nil)), promise: nil)
        context.flush()
    }
}
