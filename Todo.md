# iApplei - Todo & Analysis

**Author:** denn
**Date:** 2026-02-12
**Signed:** Claude Opus 4.6 analysis session

---

## Part 1: Codebase Analysis Summary

### Scorecard

| Dimension    | Score  | Notes |
|--------------|--------|-------|
| Code Quality | 6/10   | Builds clean, good Swift patterns, but `@unchecked Sendable` and silent error swallowing |
| Architecture | 7/10   | Strong Ollama parity, actor model correct, chat endpoint and file org need work |
| Security     | 5/10   | Localhost-only good, missing input validation, body limits, error sanitization |
| Performance  | 5/10   | Functional for dev but per-token flush and repeated disk I/O hurt at scale |

### Critical Fixes Needed

- [x] Fix `/api/chat` to pass full message history (currently only uses last user message) — *fixed via ChatSession, Mar 2026*
- [x] Fix chat template not applied on one-shot `applei run` — *fixed Mar 2026*
- [ ] Add request body size limits (no cap = OOM vector)
- [ ] Validate model names against `[a-zA-Z0-9_-]` pattern (path traversal risk)
- [ ] Batch NIO flushes instead of per-token syscalls
- [ ] Cache model registry in memory (currently reads disk on every operation)
- [ ] Make `ollamaTimestamp()` formatter a static `let` (created per-call = hundreds of allocs)
- [ ] Replace `stableHash` djb2 with actual SHA256, or drop the `sha256:` prefix
- [ ] Sanitize error messages sent to clients (currently leaks internals)

---

## Part 2: Supported Model Category Types

Based on mlx-swift-lm library analysis (checked out at `.build/checkouts/mlx-swift-lm/`):

### Language Models (48 architectures)

| Category | Models | Notes |
|----------|--------|-------|
| **Llama Family** | `llama`, `mistral` (reuses Llama) | Meta foundation, most battle-tested |
| **Qwen Family** | `qwen2`, `qwen3`, `qwen3_moe`, `qwen3_next` | Alibaba, strong multilingual + coding |
| **Gemma Family** | `gemma`, `gemma2`, `gemma3`, `gemma3_text`, `gemma3n`, `gemma3n_text` | Google DeepMind |
| **Phi Family** | `phi`, `phi3`, `phimoe` | Microsoft, excellent size-to-quality |
| **GLM Family** | `glm4`, `glm4_moe`, `glm4_moe_lite` | Z.ai/THUKEG -- our primary model |
| **DeepSeek** | `deepseek_v3` | Strong reasoning |
| **MoE Specialists** | `olmoe`, `afmoe`, `bailing_moe`, `lfm2_moe`, `qwen3_moe` | Mixture-of-Experts |
| **SSM/Hybrid** | `jamba_3b`, `falcon_h1`, `nemotron_h` | State-space + transformer hybrids |
| **Small/Efficient** | `smollm3`, `bitnet`, `lille-130m`, `nanochat` | Edge/mobile targets |
| **Cohere** | `cohere` | Enterprise RAG focus |
| **InternLM** | `internlm2` | Shanghai AI Lab |
| **OLMo** | `olmo2`, `olmo3` | Allen AI, fully open |
| **Granite** | `granite` | IBM |
| **Others** | `openelm`, `mimo`, `ernie4_5`, `lfm2`, `baichuan_m1`, `exaone4`, `gpt_oss`, `apertus`, `acereason`, `mistral3` | Various vendors |

### Vision-Language Models (11 architectures)

| Model | Notes |
|-------|-------|
| `paligemma` | Google, image understanding |
| `qwen2_vl`, `qwen2_5_vl`, `qwen3_vl` | Alibaba multimodal |
| `idefics3` | HuggingFace multimodal |
| `gemma3` (VLM) | Google vision+language |
| `smolvlm` | Small VLM |
| `fastvlm` / `llava_qwen2` | Fast inference VLM |
| `pixtral` | Mistral vision |
| `mistral3` (VLM) | Mistral multimodal |
| `lfm2_vl` | LiquidAI vision |

### Embedding Models (12 architectures)

| Model | Dims | Notes |
|-------|------|-------|
| Nomic Embed v1/v1.5 | 768 | Good general-purpose |
| BGE (micro/small/base/large/m3) | 384-1024 | BAAI, widely used |
| E5 multilingual-small | 384 | Microsoft |
| GTE Tiny | 384 | Alibaba |
| Snowflake Arctic (xs/lg) | 384-1024 | Enterprise search |
| MiniLM (L6/L12) | 384 | Fast sentence embeddings |
| Qwen3 Embedding 0.6B | 1024 | Latest from Alibaba |
| Mixedbread Large v1 | 1024 | High quality |

### Total: 71 supported architectures

---

## Part 3: Top Text Models to Test

### Priority Test Matrix

Models selected for: MLX-Swift compatibility, community adoption, size range coverage.

| # | Model | Size | Quant | Memory (est.) | Why Test |
|---|-------|------|-------|---------------|----------|
| 1 | **GLM-4.7-Flash** | 7B MoE | 4-bit | ~4.2 GB | Already have it, validate current setup |
| 2 | **Qwen3-4B-Instruct** | 4B | 4-bit | ~2.4 GB | Default mlx-swift-lm example, fast |
| 3 | **Llama-3-8B-Instruct** | 8B | 4-bit | ~4.8 GB | Reference architecture, guaranteed compat |
| 4 | **Gemma-3-4B-IT QAT** | 4B | 4-bit | ~2.4 GB | Google quality-aware training, 315k downloads |
| 5 | **Phi-3.5-mini-instruct** | 3.8B | 4-bit | ~2.3 GB | Microsoft, excellent quality/size ratio |
| 6 | **DeepSeek-R1-Qwen3-8B** | 8B | 4-bit | ~4.8 GB | Reasoning specialist |
| 7 | **Mistral-7B-Instruct-v0.3** | 7B | 4-bit | ~4.2 GB | Classic, well-tested |
| 8 | **Qwen3-Coder-Next** | 80B | 4-bit | ~48 GB | Coding specialist (needs 64GB+ RAM) |
| 9 | **SmolLM3-3B** | 3B | 4-bit | ~1.8 GB | Edge/mobile target testing |
| 10 | **LFM2.5-1.2B-Instruct** | 1.2B | 4-bit | ~0.7 GB | Smallest viable, speed testing |

### Memory Formula

```
Memory (GB) = Parameters (B) * (Bits / 8) * 1.2 overhead
```

### Conversion Plan

**Step A: Download from mlx-community (pre-converted)**
```bash
# These are already in MLX safetensors format on HuggingFace
# No Python conversion needed -- just download and register

huggingface-cli download mlx-community/Qwen3-4B-4bit --local-dir ~/ML/qwen3-4b-4bit
huggingface-cli download mlx-community/Meta-Llama-3-8B-Instruct-4bit --local-dir ~/ML/llama-3-8b-4bit
huggingface-cli download mlx-community/gemma-3-4b-it-qat-4bit --local-dir ~/ML/gemma-3-4b-4bit
huggingface-cli download mlx-community/Phi-3.5-mini-instruct-4bit --local-dir ~/ML/phi-3.5-mini-4bit
huggingface-cli download mlx-community/SmolLM3-3B-Instruct-4bit --local-dir ~/ML/smollm3-3b-4bit
```

**Step B: Convert from PyTorch (if no pre-converted exists)**
```bash
pip install mlx-lm

# Convert with 4-bit quantization
mlx_lm.convert --hf-path <hf-model-id> -q --q-bits 4 --q-group-size 64 --mlx-path ~/ML/<model-name>-4bit
```

**Step C: Register in AppleI**
```bash
# After download, register each model:
# (Requires implementing a `register` CLI command, or manually edit ~/.applei/models.json)
```

**Step D: Test each model**
```bash
# For each registered model:
applei run <model-name> "Explain quantum computing in one paragraph"
applei run <model-name> "Write a Python function to sort a list"
applei run <model-name> "Translate 'hello world' to Japanese, French, and Arabic"

# Streaming test via API:
curl -s http://localhost:11007/api/generate -d '{"model":"<name>","prompt":"Hello"}'

# Chat test:
curl -s http://localhost:11007/api/chat -d '{"model":"<name>","messages":[{"role":"user","content":"Hi"}]}'
```

### Test Criteria per Model

- [ ] Loads without errors
- [ ] Generates coherent text (>10 tokens)
- [ ] Streaming works (ndjson chunks arrive incrementally)
- [ ] Chat mode maintains context across turns
- [ ] Performance: record tok/s for each model
- [ ] Memory usage stays within expected bounds
- [ ] Clean unload (no memory leaks after switching models)

---

## Part 4: Implementation Roadmap

### Phase 1 -- Critical Fixes (from analysis)
- [x] Fix `/api/chat` message history handling — *done Mar 2026*
- [x] Chat template applied on one-shot run — *done Mar 2026*
- [ ] Add body size limit + model name validation
- [ ] Batch NIO flushes
- [ ] Cache model registry in memory

### Phase 2 -- Model Testing
- [x] Download models from mlx-community (llama, qwen3.5, qwen3.5-2b, Qwen3.5-9B, Qwen2.5-7B)
- [x] Register in models.json
- [ ] Run full test matrix against each model
- [ ] Document tok/s and memory usage per model

### Phase 3 -- Python Conversion Pipeline
- [ ] Install `mlx-lm` and `coremltools`
- [ ] Convert 2 models from PyTorch source (not pre-converted)
- [ ] Verify converted models load identically to pre-converted
- [ ] Document conversion workflow

### Phase 4 -- CoreML Comparison (optional)
- [ ] Convert one model to CoreML (.mlpackage)
- [ ] Benchmark CoreML vs MLX performance
- [ ] Evaluate Neural Engine acceleration on M4+

### Phase 5 -- AI Tool Integration (NEW - Mar 2026)
**Goal**: `applei serve` works as local backend for Claude Code, OpenCode, Codex, pi, VS Code extensions

#### Anthropic-Compatible Endpoint (`/v1/messages`)
- [ ] Add `POST /v1/messages` route to `AppleIServer.swift`
- [ ] SSE format: `event: content_block_delta` / `data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"..."}}`
- [ ] Final event: `event: message_stop`
- [ ] Error format matches Anthropic spec
- [ ] Non-streaming: `{"content":[{"type":"text","text":"..."}]}`
- Enables: `ANTHROPIC_BASE_URL=http://localhost:11007 claude --model Qwen3.5-9B-MLX-4bit`

#### `applei launch <tool>` Command
- [ ] `applei launch claude` — sets env vars + launches Claude Code against local server
- [ ] `applei launch opencode` — writes `~/.config/opencode/opencode.json` + launches
- [ ] `applei launch codex` — sets `OPENAI_BASE_URL` + launches
- [ ] `applei launch pi` — ensures `~/.pi/agent/models.json` is current + launches pi
- [ ] `applei launch continue` — writes Continue config + opens VS Code

#### CLI Model/Provider Picker TUI (on `applei` with no args)
- [ ] Arrow-key selector on launch (no args)
- [ ] Groups: MLX Models / SML (future) / Gateway
- [ ] Shows model size, family, last used
- [ ] Enter → drop into interactive REPL with selected model
- [ ] Error states: model missing, Metal not compiled, server not running

#### UI Error Handling
- [ ] Metal missing → show exact compile commands inline
- [ ] Model not found → suggest `applei pull` with HF search
- [ ] Server not running → offer to start it
- [ ] OOM / inference failure → suggest smaller model or lower context

### Phase 6 -- Backend Unification (NEW - Mar 2026)
**Goal**: One `applei` binary routing to MLX, SML, CoreML, Gateway backends

- [ ] Unified model registry with `backend` field (`mlx` | `sml` | `coreml` | `gateway`)
- [ ] Model prefix notation: `sml:general`, `coreml:my-model`, `gateway:gpt-4o`
- [ ] SML backend: Apple Intelligence on-device via Foundation Models framework
  - PATH conflict: old `/usr/local/bin/applei` is the SML CLI (built Feb 10)
  - Extract SML source, merge into unified binary
- [ ] CoreML backend: `.mlpackage` inference
- [ ] Auto-detect backend from model name/path
- [ ] TUI picker shows all backends grouped

### Phase 7 -- Fine-Tuning Pipeline (NEW - Mar 2026)
- [ ] `applei export` — convert Claude Code session logs (`~/.claude/projects/`) to JSONL
- [ ] `applei finetune <model> --data ./train.jsonl` — wrapper around `mlx_lm.lora`
- [ ] `applei finetune fuse` — merge adapter into base model
- [ ] Dataset generation loop: use running model to generate training pairs via API

---

## References

- mlx-swift-lm: https://github.com/ml-explore/mlx-swift-lm
- mlx-lm (converter): https://github.com/ml-explore/mlx-lm
- mlx-community (pre-converted models): https://huggingface.co/mlx-community
- coremltools: https://github.com/apple/coremltools
- Hugging Face exporters: https://github.com/huggingface/exporters
- Apple ML Research - On-Device LLMs: https://machinelearning.apple.com/research/core-ml-on-device-llama

---

*Generated by Claude Opus 4.6 -- 2026-02-12*
