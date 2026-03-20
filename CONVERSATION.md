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

### Next Steps
1. Fix Metal library (use xcodebuild)
2. Build applei browse TUI
3. Download Qwen3.5-2B-6BIT for testing
4. Complete GLM-4.7-Flash-MLX download (incomplete at /Users/denn/glm-4.7-flash-mlx)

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
