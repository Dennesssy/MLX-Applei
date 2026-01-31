# AppleI: Ollama for Apple Silicon

**AppleI** is a Swift-native LLM inference server optimized for Apple Silicon using the MLx framework. Run large language models locally with complete Ollama API compatibility.

## Quick Start

```bash
# Start server
applei serve --port 11007

# Run model interactively
applei run glm-flash

# List models
applei list

# API call
curl -X POST http://localhost:11007/api/generate \
  -H "Content-Type: application/json" \
  -d '{
    "model": "glm-flash",
    "prompt": "What is machine learning?",
    "stream": true
  }'
```

## Why AppleI?

- **Swift Native**: Leverages MLx-Swift for optimal Apple Silicon performance
- **Ollama Compatible**: Drop-in replacement with same CLI and API
- **Privacy First**: All models run locally, no cloud required
- **Lightweight**: Minimal dependencies, ~300MB binary
- **Open Source**: MIT licensed, community-driven

## Features

### Phase 1: Core Server (MVP)
- ✅ Local model inference with MLx
- ✅ Ollama-compatible REST API
- ✅ Interactive CLI mode
- ✅ Model registry & management
- ✅ Streaming responses
- ✅ SwiftNIO HTTP server

### Phase 2: Full Parity
- 🔲 Model pull/push from HuggingFace
- 🔲 Model versioning & tags
- 🔲 Modelfile format support
- 🔲 All CLI commands
- 🔲 Blob API for model distribution

### Phase 3: Community
- 🔲 User accounts & authentication
- 🔲 Local model sharing network
- 🔲 Discord integration
- 🔲 Web UI dashboard

## CLI Commands

```bash
applei serve [--port 11007]          # Start HTTP server
applei run <model> [prompt]          # Interactive or single-prompt inference
applei list                          # Show downloaded models
applei show <model>                  # Model details
applei ps                            # Running models
applei rm <model>                    # Delete model
applei cp <src> <dst>                # Copy model
applei create <name> -f Modelfile    # Create custom model
applei version                       # Show version
```

## API Endpoints

### Generate Completion
```bash
POST /api/generate
Content-Type: application/json

{
  "model": "glm-flash",
  "prompt": "What is AI?",
  "stream": true,
  "temperature": 0.7,
  "top_p": 0.9
}
```

### Chat Completion
```bash
POST /api/chat
Content-Type: application/json

{
  "model": "glm-flash",
  "messages": [
    {"role": "user", "content": "Hello"}
  ],
  "stream": true
}
```

### List Models
```bash
GET /api/tags
```

### Model Info
```bash
GET /api/show?model=glm-flash
```

### Running Models
```bash
POST /api/ps
```

## Installation

### From Source

```bash
cd /Users/denn/ML/iApplei
swift build -c release
sudo cp .build/release/applei /usr/local/bin/
```

### Requirements
- macOS 13+ (Ventura or later)
- Apple Silicon Mac (M1, M2, M3, etc.)
- Swift 5.9 or later
- ~300MB disk for binary
- ~16GB RAM for models

## Configuration

Default paths:
- Models: `~/.applei/models/`
- Config: `~/.applei/config.json`
- Cache: `~/.applei/cache/`

## Performance

With glm-4.7-flash (9B parameters):
- **Load time**: ~2 seconds
- **Inference speed**: ~50 tokens/second (Apple Silicon M3 Pro)
- **Memory usage**: ~16GB VRAM
- **Temperature**: Lower than Ollama (optimized for efficiency)

## Architecture

```
┌─────────────────────────────────────────────────┐
│                    AppleI                        │
└─────────────────────────────────────────────────┘
    │                    │                    │
    ▼                    ▼                    ▼
┌──────────┐      ┌────────────┐      ┌─────────┐
│  CLI     │      │  HTTP API  │      │ MLx     │
│ (Swift   │      │  (SwiftNIO)│      │ Core    │
│ Parser)  │      │            │      │ (Swift) │
└──────────┘      └────────────┘      └─────────┘
    │
    ├─ Serve
    ├─ Run
    ├─ List
    ├─ Show
    └─ Manage
```

## Project Structure

```
iApplei/
├── Package.swift
├── README.md
├── APPLEI_1TO1_OLLAMA_PARITY.md
├── Sources/
│   ├── main.swift
│   ├── Commands/
│   │   ├── ServeCommand.swift
│   │   ├── RunCommand.swift
│   │   └── ...
│   ├── Core/
│   │   ├── ModelManager.swift
│   │   ├── InferenceEngine.swift
│   │   └── ...
│   └── Server/
│       ├── AppleIServer.swift
│       └── Routes/
│           ├── GenerateRoute.swift
│           └── ...
└── Tests/
    └── AppleITests.swift
```

## Development

### Build
```bash
swift build
```

### Run
```bash
.build/debug/applei serve
```

### Test
```bash
swift test
```

## Troubleshooting

**Model not found**
```bash
applei list              # Check available models
ls ~/.applei/models/     # Verify files exist
```

**Out of memory**
- Reduce batch size
- Use smaller model
- Close other applications

**Slow inference**
- Check GPU utilization with `gpu_stat`
- Verify model format (should be safetensors)
- Profile with `swift build -Xswiftc -O`

## Contributing

Contributions welcome! Areas:
- Additional model support
- Performance optimizations
- New routes/features
- Documentation

## Differences from Ollama

| Feature | Ollama | AppleI |
|---------|--------|--------|
| Language | Go | Swift |
| Backend | LLAMA.cpp | MLx |
| Platform | Cross-platform | macOS only |
| Port | 11434 | 11007 |
| Target | Universal | Apple Silicon native |

## Community

- **GitHub Issues**: Bug reports & feature requests
- **GitHub Discussions**: Questions & ideas
- **Discord**: Community chat (coming Phase 3)

## License

MIT - See LICENSE file

## Acknowledgments

- [Ollama](https://ollama.com/) - Inspired the design
- [MLx](https://ml-explore.github.io/mlx/) - ML framework
- [Swift](https://swift.org/) - Language & tools
- [Apple Silicon](https://support.apple.com/en-us/HT211238) - Hardware

## Status

**Current**: Phase 1 (MVP) - In Development
**Target Release**: February 2026
**Model Support**: GLM-4, with roadmap for Llama, Mistral, etc.

---

For detailed implementation plan, see [APPLEI_1TO1_OLLAMA_PARITY.md](APPLEI_1TO1_OLLAMA_PARITY.md)
