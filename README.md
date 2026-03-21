# AppleI: Ollama for Apple Silicon

**AppleI** is a Swift-native LLM inference server optimized for Apple Silicon using the MLX framework. Run large language models locally with Ollama-compatible and OpenAI-compatible APIs.

## Why AppleI?

- **Swift Native**: Leverages MLX-Swift for optimal Apple Silicon performance
- **Dual API**: Ollama-compatible + OpenAI-compatible (`/v1/chat/completions`) built in
- **Privacy First**: All models run locally, no cloud required
- **Pi Integration**: Works as a local backend for the [pi coding agent](https://github.com/badlogic/pi-mono)
- **Custom Architectures**: Register new model types without forking
- **Open Source**: MIT licensed

## Quick Start

```bash
# Build
swift build

# Compile Metal shaders (required once after each build)
METAL_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
TMP=$(mktemp -d)
find "$METAL_DIR" -name "*.metal" | while read f; do
  xcrun -sdk macosx metal -c "$f" -o "$TMP/$(basename $f .metal).air" 2>/dev/null
done
xcrun -sdk macosx metallib "$TMP"/*.air -o .build/debug/mlx.metallib

# Pull a model from HuggingFace
.build/debug/applei pull mlx-community/Qwen3.5-9B-MLX-4bit

# Run one-shot
.build/debug/applei run Qwen3.5-9B-MLX-4bit "What is machine learning?"

# Start server
.build/debug/applei serve
```

> **Note**: Always use `.build/debug/applei` directly — `swift run applei` fails because it can't find the Metal library.

## Requirements

- macOS 15+ (Sequoia or later)
- Apple Silicon Mac (M1, M2, M3, M4)
- Xcode-beta (for Metal shader compilation)
- Swift 6.2+
- ~8–32GB unified memory depending on model size

## Installation

### From Source

```bash
git clone https://github.com/dennisk1/AppleI.git
cd AppleI
swift build
```

### Metal Shader Setup (required after every fresh build)

MLX needs a compiled `mlx.metallib` colocated with the binary. Run once:

```bash
# Point xcode-select at Xcode-beta if needed
sudo xcode-select -s /Applications/Xcode-beta.app/Contents/Developer

METAL_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
TMP=$(mktemp -d)
find "$METAL_DIR" -name "*.metal" | while read f; do
  xcrun -sdk macosx metal -c "$f" -o "$TMP/$(basename $f .metal).air" 2>/dev/null
done
xcrun -sdk macosx metallib "$TMP"/*.air -o .build/debug/mlx.metallib
```

If you forget, `applei run` will detect the missing file and print the exact steps to fix it.

## CLI Commands

```bash
applei serve [--port 11007]              # Start HTTP server
applei run <model> [prompt]              # Interactive REPL or one-shot inference
applei pull <hf-id>                      # Download MLX model from HuggingFace
applei add <path> --name <name>          # Register local model directory
applei rm <model>                        # Remove model from registry
applei list                              # Show all registered models
applei show                              # Model info (Ollama-compatible)
applei ps                                # Running models (Ollama-compatible)
applei models                            # Browse available pre-converted MLX models
applei convert-command                   # Convert PyTorch model to MLX format
```

### Run options

```bash
applei run <model> [prompt]
  -m, --max-tokens    Max tokens to generate (default: 256)
  -t, --temperature   Sampling temperature (default: 0.6)
      --context       KV cache size / context window in tokens (default: 131072 = 128k)
```

Examples:
```bash
# One-shot
.build/debug/applei run Qwen3.5-9B-MLX-4bit "explain transformers"

# Interactive REPL (omit prompt)
.build/debug/applei run Qwen3.5-9B-MLX-4bit

# 256k context
.build/debug/applei run Qwen3.5-9B-MLX-4bit --context 262144 "summarize this document..."

# Lower resource usage
.build/debug/applei run llama --context 8192 --max-tokens 512 "hello"
```

## API Endpoints

### Ollama-compatible

#### Generate Completion
```bash
POST /api/generate
Content-Type: application/json

{
  "model": "Qwen3.5-9B-MLX-4bit",
  "prompt": "What is machine learning?",
  "stream": true,
  "temperature": 0.7,
  "max_tokens": 512
}
```

#### Chat Completion
```bash
POST /api/chat
Content-Type: application/json

{
  "model": "Qwen3.5-9B-MLX-4bit",
  "messages": [
    {"role": "user", "content": "Hello!"}
  ],
  "stream": true
}
```

#### List Models
```bash
GET /api/tags
```

#### Model Info
```bash
POST /api/show
Content-Type: application/json

{"name": "Qwen3.5-9B-MLX-4bit"}
```

#### Running Models
```bash
GET /api/ps
```

#### Health Check
```bash
GET /health
```

---

### OpenAI-compatible

#### List Models
```bash
GET /v1/models
```

#### Chat Completions (streaming)
```bash
POST /v1/chat/completions
Content-Type: application/json

{
  "model": "Qwen3.5-9B-MLX-4bit",
  "messages": [
    {"role": "user", "content": "Write a Python hello world"}
  ],
  "stream": true,
  "max_tokens": 1024,
  "temperature": 0.6
}
```

Responses follow the OpenAI SSE format (`data: {...}\n\n`). Works with any OpenAI-compatible client, SDK, or tool.

## Pi Coding Agent Integration

AppleI can serve as the local model backend for the [pi coding agent](https://github.com/badlogic/pi-mono):

1. Start the server:
   ```bash
   .build/debug/applei serve
   ```

2. Pi reads `~/.pi/agent/models.json` — created automatically during setup with all registered models pre-configured.

3. Launch pi, then use `/model` to switch to the `applei` provider and select your local model.

All of pi's tools (read, write, edit, bash) work as normal — pi just uses your local model as the brain.

## Model Management

Models are stored in `~/.applei/models/` and tracked in `~/.applei/models.json`.

```bash
# Download from HuggingFace (MLX format)
applei pull mlx-community/Qwen3.5-9B-MLX-4bit

# Register a model you already downloaded
applei add /Users/you/ML/llama-3.2-1b-4bit --name llama

# List registered models
applei list

# Remove
applei rm mymodel
```

### Active Models

| Name | Family | Size | Quant | Notes |
|------|--------|------|-------|-------|
| `llama` | llama | 713MB | 4bit | Fast, good for testing |
| `qwen3.5` | qwen3_5 | 5.2GB | 8bit | Full quality |
| `qwen3.5-2b` | qwen3_5 | 1.1GB | 4bit | Lightweight |
| `Qwen3.5-9B-MLX-4bit` | qwen3_5 | ~5.9GB | 4bit | Best balance |

## Supported Architectures

| Architecture | Model type key | Example models |
|---|---|---|
| Llama | `llama` | Llama 3.2, Llama 3.1 |
| Qwen3.5 (hybrid) | `qwen3_5` | Qwen3.5 0.6B–9B |
| All mlx-swift-lm built-ins | auto | Qwen2.5, Mistral, Phi, Gemma, etc. |

Custom architectures can be added in `Sources/Models/` — see `Qwen35.swift` as a template.

The Qwen3.5 architecture is a hybrid linear/full attention model (GatedDeltaNet + softmax attention) ported from `mlx_lm`. Qwen3.5 models output `<think>` blocks (chain-of-thought) — this is expected behavior.

## Configuration

Default paths:
- Models: `~/.applei/models/`
- Registry: `~/.applei/models.json`
- Config: `~/.applei/config.json`

Server defaults:
- Port: `11007`
- Max cached models in pool: `3`

## Performance

Approximate benchmarks on Apple Silicon (M-series):

| Model | Size | Speed | RAM |
|-------|------|-------|-----|
| Llama 3.2 1B 4bit | 713MB | ~80 tok/s | ~2GB |
| Qwen3.5 2B 4bit | 1.1GB | ~50 tok/s | ~3GB |
| Qwen3.5 9B 4bit | 5.9GB | ~11 tok/s | ~8GB |
| Qwen3.5 full 8bit | 5.2GB | ~15 tok/s | ~7GB |

Tips:
- Lower `--context` to reduce KV cache memory (default 128k)
- Use `--max-tokens` to cap generation length
- Pre-warm models with `applei serve --warm Qwen3.5-9B-MLX-4bit`

## Architecture

```
┌─────────────────────────────────────────────────────┐
│                     AppleI                          │
└─────────────────────────────────────────────────────┘
         │                    │                    │
         ▼                    ▼                    ▼
   ┌──────────┐      ┌────────────────┐      ┌─────────┐
   │  CLI     │      │  HTTP Server   │      │  MLX    │
   │ (Arg-    │      │  (SwiftNIO)    │      │  Swift  │
   │  Parser) │      │                │      │  Core   │
   └──────────┘      └────────────────┘      └─────────┘
         │                    │
         │            ┌───────┴────────┐
         │            │                │
         ▼            ▼                ▼
    Commands     Ollama API      OpenAI API
    serve/run    /api/chat       /v1/chat/
    pull/add     /api/generate   completions
    list/rm      /api/tags       /v1/models
```

## Project Structure

```
iApplei/
├── Package.swift
├── README.md
├── .claude/CLAUDE.md              ← architecture notes
├── Sources/
│   ├── CLI.swift                  ← all commands
│   ├── Commands/
│   │   └── ConvertCommand.swift   ← PyTorch → MLX conversion
│   ├── Core/
│   │   ├── InferenceEngine.swift  ← model load + generation
│   │   ├── ModelManager.swift     ← ~/.applei/models.json registry
│   │   ├── MetalCheck.swift       ← Metal preflight verification
│   │   ├── Config.swift           ← ~/.applei/config.json
│   │   └── Paths.swift
│   ├── Models/
│   │   └── Qwen35.swift           ← Qwen3.5 hybrid attention (qwen3_5)
│   └── Server/
│       ├── AppleIServer.swift     ← SwiftNIO HTTP + route dispatch
│       ├── ModelPool.swift        ← model caching + pre-warming
│       └── StreamingResponse.swift
```

## Development

### Build (debug)
```bash
swift build
```

### Run directly
```bash
.build/debug/applei serve
.build/debug/applei run Qwen3.5-9B-MLX-4bit "hello"
```

### Release build
```bash
swift build -c release
# Note: currently crashes in the Tokenizers package (Swift 6 compiler SIL bug
# under whole-module optimization). Use debug build for now.
# Workaround: swift build -c release -Xswiftc -Onone
```

### Adding a new model architecture
1. Create `Sources/Models/YourModel.swift` (use `Qwen35.swift` as template)
2. Add registration call in `CLI.swift` `run()` methods
3. No `Package.swift` changes needed — SPM auto-includes new files

## Troubleshooting

**`MLX error: Failed to load the default metallib`**
Metal shaders not compiled yet. `applei run` will print exact fix commands. Manually:
```bash
METAL_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
TMP=$(mktemp -d)
find "$METAL_DIR" -name "*.metal" | while read f; do
  xcrun -sdk macosx metal -c "$f" -o "$TMP/$(basename $f .metal).air" 2>/dev/null
done
xcrun -sdk macosx metallib "$TMP"/*.air -o .build/debug/mlx.metallib
```

**`xcrun: error: unable to find utility 'metal'`**
Metal toolchain not installed. Download via Xcode:
```bash
xcodebuild -downloadComponent MetalToolchain
```

**Release build crashes**
Known Swift 6 compiler SIL bug in Tokenizers under whole-module optimization. Use debug build.

**Model not found**
```bash
applei list              # check registered models
ls ~/.applei/models/     # verify files exist
```

**Out of memory**
- Lower `--context` (try 8192 or 16384)
- Use a smaller / more quantized model
- Close other applications using GPU memory

**Slow inference**
- Verify Metal library is compiled (GPU not being used otherwise)
- Use a 4bit quantized model
- Lower context window

## Differences from Ollama

| Feature | Ollama | AppleI |
|---------|--------|--------|
| Language | Go | Swift |
| Backend | llama.cpp | MLX (Apple Silicon native) |
| Platform | Cross-platform | macOS / Apple Silicon only |
| Default port | 11434 | 11007 |
| OpenAI compat | via proxy | built-in |
| Custom architectures | Modelfile | Swift + auto-register |

## Contributing

Contributions welcome. High-value areas:
- Additional model architecture ports
- Performance optimizations (batching, quantization)
- Modelfile format support
- Web UI / dashboard
- Windows / Linux (via MLX port)

## Status

| Feature | Status |
|---------|--------|
| SwiftNIO HTTP server | ✅ |
| Ollama API (`/api/chat`, `/api/generate`, `/api/tags`) | ✅ |
| OpenAI API (`/v1/chat/completions`, `/v1/models`) | ✅ |
| Streaming (SSE + NDJSON) | ✅ |
| Model registry + `pull`/`add`/`rm` | ✅ |
| HuggingFace download | ✅ |
| Chat template | ✅ |
| 128k context window (configurable) | ✅ |
| Metal preflight check | ✅ |
| Pi coding agent integration | ✅ |
| Qwen3.5 hybrid architecture | ✅ |
| Model pre-warming | ✅ |
| Release build | ⚠️ compiler bug workaround needed |
| Vision / multimodal | 🔲 |
| Tool calling | 🔲 |
| Model versioning / tags | 🔲 |

## License

MIT

## Acknowledgments

- [Ollama](https://ollama.com/) — inspired the design and API
- [MLX](https://ml-explore.github.io/mlx/) — Apple Silicon ML framework
- [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) — Swift LLM layer
- [pi](https://github.com/badlogic/pi-mono) — coding agent integration
- [HuggingFace](https://huggingface.co/mlx-community) — pre-converted MLX models
