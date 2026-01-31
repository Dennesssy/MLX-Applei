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
- **Model Loading**: Direct safetensors loading + MLx bindings
- **Inference**: MLx-Swift C++ layer
- **CLI**: ArgumentParser calling HTTP API
- **NOT**: mlx-swift-lm's ChatSession/ChatTemplate

## Incremental Steps

### Step 1: Model Loading Test (Current)
1. Create `Package.swift` with mlx-swift-lm dependency
2. Create minimal `Sources/main.swift` that loads model
3. Run: `swift build`
4. Test: Load glm-4.7-flash-4bit, run simple prompt
5. **Success**: Model loads and generates text

### Step 2: RunCommand (Interactive Mode)
1. Add ArgumentParser to Package.swift
2. Create `RunCommand.swift` with interactive REPL
3. Support: `applei run glm-flash [prompt]`
4. Support: Interactive mode with multi-turn conversation

### Step 3: Model Registry
1. Create `ModelManager.swift` to track models
2. Implement `~/.applei/models.json` registry
3. Create `ListCommand.swift` for `applei list`
4. Support model aliasing (glm-flash → /Users/denn/ML/glm-4.7-flash-4bit)

### Step 4: HTTP Server (SwiftNIO)
1. Add swift-nio to Package.swift
2. Create `AppleIServer.swift` (SwiftNIO bootstrap)
3. Create `HTTPHandler.swift` (route dispatcher)
4. Implement `POST /api/generate` endpoint
5. Support streaming responses

### Step 5: Additional Routes
1. `POST /api/chat` (conversation)
2. `GET /api/tags` (list models)
3. `GET /api/show` (model details)
4. `POST /api/ps` (running models)
5. `GET /health` (server status)

### Step 6: CLI Commands
1. `ServeCommand` - Start HTTP server
2. `ShowCommand` - Model details
3. `PsCommand` - Running models
4. `CopyCommand` - Clone models
5. `DeleteCommand` - Remove models

### Step 7: Phase 2+ Features
- Model pull/push
- Modelfile support
- Version/tagging system
- User accounts (Phase 3)

## Success Criteria per Step
- Step 1: `swift build` succeeds, model loads, generates 10+ tokens
- Step 2: `applei run glm-flash "hello"` works interactively
- Step 3: `applei list` shows models, aliases work
- Step 4: `curl /api/generate` returns streaming JSON
- Step 5: All core endpoints functional
- Step 6: CLI parity with Ollama core commands

## Key Files Structure (Build as you go)
```
iApplei/
├── Package.swift                  # Step 1
├── .claude/CLAUDE.md              # This file
├── Sources/
│   ├── main.swift                 # Step 1
│   ├── Commands/
│   │   ├── RunCommand.swift       # Step 2
│   │   ├── ListCommand.swift      # Step 3
│   │   └── ServeCommand.swift     # Step 4
│   ├── Core/
│   │   ├── ModelManager.swift     # Step 3
│   │   └── InferenceEngine.swift  # Step 1
│   └── Server/
│       ├── AppleIServer.swift     # Step 4
│       ├── HTTPHandler.swift      # Step 4
│       └── Routes/
│           ├── GenerateRoute.swift    # Step 4
│           └── (more routes Step 5)
└── README.md                      # Maintain as you build
```

## Model Reference
- **Path**: `/Users/denn/ML/glm-4.7-flash-4bit/`
- **Format**: safetensors (4-bit quantized)
- **Size**: ~16GB
- **Architecture**: GLM4MoeLiteForCausalLM
- **Status**: Ready to load

## Git Workflow
1. `git init` - Initialize repo
2. After each step → `git add . && git commit -m "Step N: [description]"`
3. Keep commits atomic and focused
4. Reference APPLEI_1TO1_OLLAMA_PARITY.md for full scope

## Notes
- Focus on working code over perfect architecture
- Test model loading before building anything else
- Skip HTTP server until RunCommand works
- Add error handling incrementally
- Keep binary size in check (target: <300MB)
