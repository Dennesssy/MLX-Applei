# AppleI Development Session - March 10, 2026

## Summary

### Model Discovery
- User has 3 models: llama-3.2-1b-4bit, glm-4.7-flash-4bit, qwen3.5-2b-4bit
- Qwen3.5-2B not supported by MLXLM (qwen3_5 architecture too new)
- Recommended: mlx-community/Qwen3.5-2B-6BIT (37k downloads, best balance)

### GLM-4.7-Flash Variants Available
| Model | Quant | Size | Downloads |
|-------|-------|------|-----------|
| LMSTUDIO-COMMUNITY/GLM-4.7-FLASH-MLX-6BIT | 6-bit | 24GB | 774k |
| LMSTUDIO-COMMUNITY/GLM-4.7-FLASH-MLX-8BIT | 8-bit | 30GB | 784k |
| MLX-COMMUNITY/GLM-4.7-FLASH-4BIT | 4-bit | 16GB | 42.8k |

### Commits Made (4 total)
1. `33505f4` - Add ModelPool for model warmup and caching
2. `482be20` - Integrate ModelPool into AppleIServer
3. `9fa74ba` - Add model warmup CLI and command improvements
4. `83fb2b5` - Fix build errors for Swift 6

### New Features Added
- ModelPool.swift: LRU cache for pre-loaded models
- Config.swift: ~/.applei/config.json support
- CLI --warm flag: Pre-load models on server start
- CLI --use-config flag: Read warm models from config

### Build Status
- ✅ Debug build compiles successfully
- ⚠️ Metal library error during inference (needs xcodebuild)
- Commands working: list, show, ps
- Commands broken: run, serve (Metal issue)

### TUI Browser Plan (NOT YET BUILT)
```
applei browse
├── Uses SwiftTUI from /Users/denn/ML/STUI/SwiftTUITemplate
├── 3-panel layout: Series | Models | Details
├── Arrow key navigation
└── Integration: Add BrowseCommand to CLI.swift
```

### File Structure for TUI
```
Sources/
├── CLI.swift (add BrowseCommand)
├── Browse/
│   ├── Models.swift (HF metadata)
│   ├── Components.swift (Header, StatusBar)
│   └── Panels.swift (3-panel layout)
```

### Next Steps (from Mar 10 session)
1. Fix Metal library (use xcodebuild)
2. Build applei browse TUI
3. Download Qwen3.5-2B-6BIT for testing
4. Complete GLM-4.7-Flash-MLX download (incomplete at /Users/denn/glm-4.7-flash-mlx)

---

# AppleI Development Session - March 20–24, 2026

## Summary

### Swift Upgrade
- Upgraded to Swift 6.2.4 — broke release build (same Tokenizers SIL bug, still use debug)
- Fixed `ConvertCommand.swift` Swift 6.2 compile error (immutable `let` reassignment in loop)

### New Features Shipped
- **Chat template fix**: one-shot `applei run` now uses `ChatSession` (was raw `UserInput(prompt:)`)
- **Metal preflight** (`Sources/Core/MetalCheck.swift`): `applei run` checks for `mlx.metallib`, prints exact fix steps if missing
- **128k context window**: `--context` flag on `applei run`, default 131072, wired to `GenerateParameters.maxKVSize`
- **OpenAI-compat API**: `POST /v1/chat/completions` + `GET /v1/models` added to `AppleIServer.swift`
- **Pi coding agent integration**: `~/.pi/agent/models.json` configured with all registered models
- **EOS token fix**: added `generation_config.json` to Qwen3.5-9B-MLX-4bit with correct token IDs (248044, 248046)

### Models Added
- `Qwen3.5-9B-MLX-4bit` — 5.9GB, 4bit, ~11 tok/s, trending #1 on mlx-community
- `Qwen2.5-7B-Instruct-4bit` — 4.3GB, 4bit (pulled during earlier test)

### PATH Conflict Identified
- `/usr/local/bin/applei` = old Apple Intelligence CLI (SML/on-device, built Feb 10)
- `.build/debug/applei` = this MLX project
- Plan: unify both into single binary with `sml:` prefix routing (Phase 6)

### Architecture Vision: Unified Backends
One `applei` binary routing to:
- `mlx:` — MLX quantized models (current)
- `sml:` — Apple Intelligence on-device (Foundation Models framework)
- `coreml:` — CoreML .mlpackage
- `gateway:` — external API

### Ollama `ollama launch` Discovery
Ollama added `ollama launch claude/opencode/codex` — sets env vars to redirect AI tool API calls to local server. AppleI will implement `applei launch <tool>` same way. Requires `/v1/messages` (Anthropic compat) for Claude Code.

### Fine-Tuning Discussion
- MLX training via `mlx_lm.lora` + JSONL datasets
- Can use running 9B model to generate training data via API
- Plan: `applei export` to convert Claude Code session logs → JSONL

### Commits This Session
- `5c450fa` — Add OpenAI compat API, chat template fix, Metal preflight, context window, pi integration

### Next Steps
1. Add `POST /v1/messages` Anthropic-compat endpoint → enables `claude --model Qwen3.5-9B-MLX-4bit`
2. Build `applei launch <tool>` command
3. Build CLI TUI picker (arrow-key model selector on no-args launch)
4. Extract SML source from `/usr/local/bin/applei`, merge into unified binary
5. `applei export` for chat log → JSONL fine-tuning pipeline

### Commands Reference
```bash
# Current working commands
applei list
applei show <model>
applei serve --warm llama,qwen
applei serve --use-config

# To build with Metal support
xcodebuild -scheme applei -destination 'platform=macOS' build

# Download recommended models
huggingface-cli download mlx-community/Qwen3.5-2B-6BIT --local-dir /Users/denn/ML/qwen3.5-2b-6bit
huggingface-cli download LMSTUDIO-COMMUNITY/GLM-4.7-FLASH-MLX-6BIT --local-dir /Users/denn/glm-4.7-flash-mlx
```
