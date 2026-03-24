⏺ AppleI Development Strategy

## Core Approach
**Build our own API layer** on top of MLx-Swift, not adapting to mlx-swift-lm's high-level API.

Why:
- ✅ Full control over architecture (matches Ollama 1:1)
- ✅ Can load safetensors files directly
- ✅ Direct MLx C++ inference calls
- ✅ SwiftNIO HTTP server as primary interface
- ✅ CLI commands as thin wrappers around HTTP API

Correct stack:
- **HTTP API**: SwiftNIO (primary interface)
- **Model Loading**: mlx-swift-lm LLMModelFactory + custom model type registry
- **Inference**: MLx-Swift C++ layer via MLXLMCommon
- **CLI**: ArgumentParser
- **Custom models**: registered via `LLMTypeRegistry.shared.registerModelType(...)`

## Current Status (March 2026)

### ✅ Completed
- Full CLI + HTTP server working
- `applei serve` — SwiftNIO HTTP server on port 11007
- `applei run <model> [prompt]` — interactive REPL or one-shot
  - `--context` flag (default 131072 = 128k) → `GenerateParameters.maxKVSize`
  - Metal preflight check with actionable error message
  - Chat template applied via `ChatSession` (not raw prompt)
- `applei pull <hf-id>` — download from HuggingFace
- `applei add <path> --name <name>` — register local model directory
- `applei rm <name>` — remove from registry
- `applei list` — show registered models
- `applei show`, `applei ps` — Ollama-compatible endpoints
- Model registry at `~/.applei/models.json`
- ModelPool for pre-warming models
- Qwen3.5 architecture ported (`qwen3_5` model type)
- OpenAI-compatible API: `POST /v1/chat/completions`, `GET /v1/models`
- Pi coding agent integration via `~/.pi/agent/models.json`
- EOS token fix for Qwen3.5 (generation_config.json)

### Active Models (registered in ~/.applei/models.json)
| Name | Family | Size | Quant | Path |
|------|--------|------|-------|------|
| llama | llama | 713MB | 4bit | /Users/denn/ML/llama-3.2-1b-4bit |
| qwen3.5 | qwen3_5 | 5.2GB | 8bit | /Users/denn/.applei/models/qwen3.5 |
| qwen3.5-2b | qwen3_5 | 1.1GB | 4bit | /Users/denn/ML/qwen3.5-2b-4bit |
| Qwen2.5-7B-Instruct-4bit | qwen2 | 4.3GB | 4bit | /Users/denn/.applei/models/Qwen2.5-7B-Instruct-4bit |
| Qwen3.5-9B-MLX-4bit | qwen3_5 | 5.9GB | 4bit | /Users/denn/.applei/models/Qwen3.5-9B-MLX-4bit |

### PATH Conflict Note
There are TWO `applei` binaries:
- `/usr/local/bin/applei` — old Apple Intelligence CLI (SML/on-device, Feb 10)
- `.build/debug/applei` — this MLX project (always use this directly)
Unification of MLX + SML + CoreML backends is planned next.

## Running the Binary

### Build
```bash
swift build
```

### Metal Shader Setup (required after fresh build)
MLX needs a compiled `mlx.metallib` colocated with the binary.
Run once after building (requires Xcode-beta + Metal toolchain):
```bash
METAL_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal"
TMP=$(mktemp -d)
find "$METAL_DIR" -name "*.metal" | while read f; do
  xcrun -sdk macosx metal -c "$f" -o "$TMP/$(basename $f .metal).air" 2>/dev/null
done
xcrun -sdk macosx metallib "$TMP"/*.air -o .build/debug/mlx.metallib
```

### Run
```bash
.build/debug/applei run qwen3.5 "hello"
.build/debug/applei serve
```

**Note**: `swift run applei ...` doesn't work — Metal library not found. Always use `.build/debug/applei` directly.

### Xcode Setup
- Xcode-beta installed at `/Applications/Xcode-beta.app`
- Must run `sudo xcode-select -s /Applications/Xcode-beta.app/Contents/Developer` before Metal compilation
- Metal toolchain downloaded via `xcodebuild -downloadComponent MetalToolchain`
- Release build crashes (Swift 6 compiler SIL bug in Tokenizers package) — use debug build

## Custom Model Architecture (Qwen3.5)

`Sources/Models/Qwen35.swift` — port of `mlx_lm/models/qwen3_5.py`

Key design:
- Hybrid: linear (GatedDeltaNet) + full (softmax) attention
- Layer is linear if `(layerIdx + 1) % full_attention_interval != 0`
- Full attention layers → `KVCacheSimple`; linear layers → `MambaCache`
- Weight layout differs from `qwen3_next`: uses separate `in_proj_qkv`, `in_proj_z`, `in_proj_b`, `in_proj_a`
- Registered at startup: `await registerQwen35ModelType()`
- Config is nested: outer `model_type: "qwen3_5"` wraps `text_config: {...}`

To add a new model type:
1. Create `Sources/Models/YourModel.swift` (see Qwen35.swift as template)
2. Add registration call in CLI.swift `run()` methods
3. File is auto-included by SPM (no Package.swift change needed)

## Key Files
```
iApplei/
├── Package.swift
├── .claude/CLAUDE.md              ← this file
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
│   │   ├── Qwen35.swift           ← Qwen3.5 architecture (qwen3_5)
│   │   └── GLM4MoELiteFixed.swift ← excluded from build (WIP)
│   └── Server/
│       ├── AppleIServer.swift     ← Ollama + OpenAI compat routes
│       ├── ModelPool.swift
│       ├── StreamingResponse.swift
│       └── CloudKitHandler.swift
```

## Git Workflow
- Commit after each meaningful feature
- Branch: `master`
- Remote: ahead by 6+ commits (not pushed)

## Notes
- `swift run applei` fails with Metal error — always use `.build/debug/applei` directly
- Release build (`-c release`) crashes in Tokenizers — use debug for now
- Qwen3.5 models output `<think>` blocks (chain-of-thought) — expected behavior
- glm-flash model path deleted — removed from registry
