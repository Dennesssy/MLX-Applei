# AppleI: 1:1 Ollama Parity Plan

**Goal**: Build a Swift-native MLx inference server for macOS with complete Ollama API compatibility.

**Model**: `/Users/denn/ML/glm-4.7-flash-4bit/` (16GB, ready)
**Framework**: MLx-Swift-LM + SwiftNIO
**Status**: Architecture finalized, ready to build

---

## Project Structure

```
/Users/denn/ML/iApplei/
├── Package.swift                          # Swift package manifest
├── README.md                              # (existing - update)
├── APPLEI_1TO1_OLLAMA_PARITY.md          # This document
├── Sources/
│   ├── main.swift                         # Entry point
│   ├── Commands/
│   │   ├── ServeCommand.swift             # applei serve --port 11007
│   │   ├── RunCommand.swift               # applei run <model> [prompt]
│   │   ├── ListCommand.swift              # applei list
│   │   ├── PsCommand.swift                # applei ps (running models)
│   │   ├── ShowCommand.swift              # applei show <model>
│   │   ├── PullCommand.swift              # applei pull <model-name>
│   │   ├── PushCommand.swift              # applei push <model-name>
│   │   ├── CopyCommand.swift              # applei cp <src> <dst>
│   │   ├── DeleteCommand.swift            # applei rm <model>
│   │   └── CreateCommand.swift            # applei create <name> -f Modelfile
│   ├── Core/
│   │   ├── ModelManager.swift             # Registry, caching, lifecycle
│   │   ├── InferenceEngine.swift          # MLx inference wrapper
│   │   ├── Paths.swift                    # ~/.applei/ structure
│   │   ├── ModelConfiguration.swift       # JSON model metadata
│   │   └── Errors.swift                   # Error handling
│   └── Server/
│       ├── AppleIServer.swift             # SwiftNIO server bootstrap
│       ├── HTTPHandler.swift              # Request routing
│       └── Routes/
│           ├── GenerateRoute.swift        # POST /api/generate
│           ├── ChatRoute.swift            # POST /api/chat
│           ├── EmbedRoute.swift           # POST /api/embed
│           ├── TagsRoute.swift            # GET /api/tags
│           ├── ShowRoute.swift            # GET /api/show
│           ├── CreateRoute.swift          # POST /api/create
│           ├── DeleteRoute.swift          # DELETE /api/delete
│           ├── PullRoute.swift            # POST /api/pull
│           ├── PushRoute.swift            # POST /api/push
│           ├── CopyRoute.swift            # POST /api/copy
│           ├── PsRoute.swift              # POST /api/ps
│           ├── VersionRoute.swift         # GET /api/version
│           ├── BlobRoute.swift            # HEAD/POST /api/blobs/{digest}
│           └── HealthRoute.swift          # GET /health
├── Tests/
│   └── AppleITests.swift                  # Basic tests
└── .gitignore                             # Exclude models, cache
```

---

## 1:1 Feature Parity Matrix

### CLI Commands (Ollama → AppleI)

| Ollama Command | AppleI Command | Implementation | Status |
|---|---|---|---|
| `ollama serve [--port 11434]` | `applei serve [--port 11007]` | ServeCommand | ✅ Planned |
| `ollama run <model>` | `applei run <model> [prompt]` | RunCommand | ✅ Planned |
| `ollama list` | `applei list` | ListCommand | ✅ Planned |
| `ollama ps` | `applei ps` | PsCommand | ✅ Planned |
| `ollama show <model>` | `applei show <model>` | ShowCommand | ✅ Planned |
| `ollama pull <model>` | `applei pull <model>` | PullCommand | ⏳ Phase 2 |
| `ollama push <model>` | `applei push <model>` | PushCommand | ⏳ Phase 2 |
| `ollama cp <src> <dst>` | `applei cp <src> <dst>` | CopyCommand | ✅ Planned |
| `ollama rm <model>` | `applei rm <model>` | DeleteCommand | ✅ Planned |
| `ollama create <name> -f Modelfile` | `applei create <name> -f Modelfile` | CreateCommand | ⏳ Phase 2 |
| `ollama version` | `applei version` | Built-in | ✅ Planned |

### HTTP API Endpoints (Ollama → AppleI)

| Ollama Endpoint | AppleI Endpoint | Format | Streaming | Status |
|---|---|---|---|---|
| `POST /api/generate` | `POST /api/generate` | JSON | ✅ Yes | ✅ Planned |
| `POST /api/chat` | `POST /api/chat` | JSON | ✅ Yes | ✅ Planned |
| `GET /api/tags` | `GET /api/tags` | JSON | ❌ No | ✅ Planned |
| `GET /api/show` | `GET /api/show` | JSON | ❌ No | ✅ Planned |
| `POST /api/create` | `POST /api/create` | JSON | ❌ No | ⏳ Phase 2 |
| `DELETE /api/delete` | `DELETE /api/delete` | JSON | ❌ No | ✅ Planned |
| `POST /api/pull` | `POST /api/pull` | JSON | ✅ Yes | ⏳ Phase 2 |
| `POST /api/push` | `POST /api/push` | JSON | ✅ Yes | ⏳ Phase 2 |
| `POST /api/copy` | `POST /api/copy` | JSON | ❌ No | ✅ Planned |
| `POST /api/ps` | `POST /api/ps` | JSON | ❌ No | ✅ Planned |
| `GET /api/version` | `GET /api/version` | JSON | ❌ No | ✅ Planned |
| `POST /api/embed` | `POST /api/embed` | JSON | ❌ No | ⏳ Phase 2 |
| `HEAD /api/blobs/{digest}` | `HEAD /api/blobs/{digest}` | - | - | ⏳ Phase 2 |
| `POST /api/blobs/{digest}` | `POST /api/blobs/{digest}` | Binary | - | ⏳ Phase 2 |

### Request/Response Format Parity

**POST /api/generate** (Streaming)
```json
Request:
{
  "model": "glm-flash",
  "prompt": "What is machine learning?",
  "stream": true,
  "temperature": 0.7,
  "top_p": 0.9,
  "top_k": 40
}

Response (streamed):
{"response":"Machine","done":false}
{"response":" learning","done":false}
{"response":" is...","done":true,"total_duration":1234567890}
```

**POST /api/chat** (Conversational)
```json
Request:
{
  "model": "glm-flash",
  "messages": [
    {"role": "user", "content": "Hello"},
    {"role": "assistant", "content": "Hi there!"}
  ],
  "stream": true
}

Response (streamed):
{"message":{"role":"assistant","content":"How"},"done":false}
{"message":{"role":"assistant","content":" can"},"done":false}
```

**GET /api/tags** (Model List)
```json
Response:
{
  "models": [
    {
      "name": "glm-flash:latest",
      "modified_at": "2026-01-31T00:00:00.000Z",
      "size": 16000000000,
      "digest": "abc123..."
    }
  ]
}
```

---

## User Account & Community Features (Phase 3)

**Ollama Features** → **AppleI Implementation**

| Feature | Ollama | AppleI Phase 3 | Details |
|---|---|---|---|
| User Accounts | ✅ ollama.com accounts | 🔲 Local user system | JWT tokens, ~/.applei/auth |
| Model Library | ✅ ollama.com/library | 🔲 Local registry | Cache model metadata |
| Model Sharing | ✅ Push/pull to hub | 🔲 Local registry only | Push to local server |
| Notifications | ✅ New releases | 🔲 Local update check | GitHub releases polling |
| Community | ✅ ollama.com/community | 🔲 Discord channel | Create AppleI Discord |
| Cloud Services | ✅ Paid tier | 🔲 Not planned | Keep local-only |

---

## Implementation Phases

### Phase 1: Core Server (MVP - Week 1)
**Goal**: `applei run glm-flash "Hello"` works

- ✅ Package.swift with mlx-swift-lm dependencies
- ✅ ArgumentParser CLI structure
- ✅ ModelManager wrapping MLXModelFactory
- ✅ InferenceEngine with ChatSession
- ✅ SwiftNIO HTTP server bootstrap
- ✅ Core routes: `/api/generate`, `/api/chat`, `/api/tags`, `/health`
- ✅ Local model registry (~/.applei/models.json)
- ✅ RunCommand with interactive mode
- ✅ ServeCommand as HTTP server

**Test**:
```bash
applei run glm-flash "What is Swift?"
applei serve --port 11007
curl http://localhost:11007/api/generate -d '{"model":"glm-flash","prompt":"Hello"}'
```

### Phase 2: Model Management (Week 2)
**Goal**: `applei pull`, `applei create`, full CLI parity

- ✅ PullCommand (HuggingFace Hub download)
- ✅ CreateCommand (Modelfile support)
- ✅ PushCommand (local push)
- ✅ ShowCommand (model details)
- ✅ PsCommand (running models)
- ✅ CopyCommand (model duplication)
- ✅ DeleteCommand (remove model)
- ✅ Blob API for weight distribution
- ✅ Model version/tag system (e.g., `glm-flash:latest`)
- ✅ Modelfile format parsing

**Test**:
```bash
applei pull llama2
applei show llama2
applei create my-model -f Modelfile
applei ps
```

### Phase 3: User System & Community (Month 2)
**Goal**: User accounts, model sharing, community features

- 🔲 JWT authentication
- 🔲 User model registry (~/.applei/users/{name}/models)
- 🔲 Local model hub (share within network)
- 🔲 Discord community integration
- 🔲 GitHub releases integration
- 🔲 Telemetry opt-in (privacy-first)
- 🔲 Web UI dashboard

---

## Dependencies

```swift
// Package.swift
.package(url: "https://github.com/ml-explore/mlx-swift-lm.git", .upToNextMinor(from: "2.30.3")),
.package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
.package(url: "https://github.com/apple/swift-nio.git", from: "2.60.0"),
.package(url: "https://github.com/apple/swift-nio-http.git", from: "1.0.0"),

// Phase 2 additions:
// .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.0.0"),

// Phase 3 additions:
// .package(url: "https://github.com/auth0-community/JWTKit.swift", from: "4.0.0"),
// .package(url: "https://github.com/vapor/vapor.git", from: "4.0.0"),
```

---

## Build & Installation

```bash
cd /Users/denn/ML/iApplei

# Build (development)
swift build

# Build (release)
swift build -c release

# Install to /usr/local/bin
sudo cp .build/release/applei /usr/local/bin/

# Or run directly
.build/release/applei serve --port 11007
```

---

## Default Paths & Configuration

| Path | Purpose |
|---|---|
| `~/.applei/` | Root directory |
| `~/.applei/models/` | Downloaded models |
| `~/.applei/models.json` | Model registry |
| `~/.applei/config.json` | User configuration |
| `~/.applei/cache/` | Inference cache |
| `~/.applei/auth/` | Auth tokens (Phase 3) |
| `~/.applei/users/` | User accounts (Phase 3) |

---

## Success Criteria

### Phase 1 (MVP)
- [ ] `applei run glm-flash "hello"` returns response
- [ ] `applei serve` starts HTTP server on port 11007
- [ ] `curl /api/generate` returns streaming JSON
- [ ] `applei list` shows registered models
- [ ] Binary size < 300MB (with mlx-swift)
- [ ] Startup time < 2 seconds

### Phase 2 (Full Parity)
- [ ] All CLI commands implemented
- [ ] All API endpoints functional
- [ ] Model versions/tags working
- [ ] Modelfile format supported
- [ ] GitHub API integration for pulls

### Phase 3 (Community)
- [ ] User system working
- [ ] Model sharing across network
- [ ] Discord bot integration
- [ ] Web UI dashboard

---

## Differences from Ollama

| Aspect | Ollama | AppleI |
|---|---|---|
| **Language** | Go | Swift |
| **Model Format** | GGUF (quantized) | MLx (quantized) |
| **Backend** | LLAMA.cpp (C/CUDA) | MLx-Swift |
| **Target** | Cross-platform | macOS only |
| **Port** | 11434 | 11007 |
| **Community Hub** | ollama.com | Local-first |
| **MLx Support** | Experimental | Native |
| **Apple Silicon** | Supported | Optimized |
| **Customization** | Full control | Same as Ollama |

---

## Known Limitations (By Phase)

### Phase 1
- ❌ No model pull from HuggingFace (use manual download)
- ❌ No embeddings API
- ❌ No vision models (chat templates only)
- ❌ No function calling/tool use
- ❌ Single model at a time (sequential)

### Phase 2
- ❌ No embeddings API
- ❌ No vision models
- ❌ No concurrent model loading
- ❌ No distributed serving

### Phase 3+
- 🔲 Vision model support
- 🔲 Embedding model support
- 🔲 Function calling
- 🔲 Multi-model serving

---

## Resources

- [Ollama Official Website](https://ollama.com/)
- [Ollama GitHub](https://github.com/ollama/ollama)
- [Ollama API Docs](https://github.com/ollama/ollama/blob/main/docs/api.md)
- [MLx-Swift Documentation](https://ml-explore.github.io/mlx-swift/)
- [MLx-Swift-LM Porting Guide](https://github.com/ml-explore/mlx-swift-lm)
- [Swift ArgumentParser](https://github.com/apple/swift-argument-parser)
- [SwiftNIO Documentation](https://swiftpackageindex.com/apple/swift-nio)
- [URLSession Documentation](https://developer.apple.com/documentation/foundation/urlsession)

---

## Next Steps

1. ✅ Create Package.swift
2. ✅ Scaffold file structure
3. ✅ Implement main.swift with ArgumentParser
4. ✅ Build ModelManager + InferenceEngine
5. ✅ Setup SwiftNIO server + routes
6. ✅ Test with glm-4.7-flash-4bit model
7. Push Phase 1 to GitHub
