//
//  Qwen35.swift
//  AppleI
//
//  Port of https://github.com/ml-explore/mlx-lm/blob/main/mlx_lm/models/qwen3_5.py
//  Architecture: Qwen3_5ForConditionalGeneration
//  Key feature: Hybrid linear (GatedDeltaNet) + full attention layers
//

import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import MLXNN

// MARK: - Gated Delta Helpers (private, self-contained)

private func computeQwen35GatedDeltaG(_ aLog: MLXArray, _ a: MLXArray, _ dtBias: MLXArray)
    -> MLXArray
{
    let decay = exp(-exp(aLog.asType(.float32)) * softplus(a + dtBias))
    return decay.asType(aLog.dtype)
}

private func qwen35GatedDeltaStepOps(
    q: MLXArray,
    k: MLXArray,
    v: MLXArray,
    g: MLXArray,
    beta: MLXArray,
    state: MLXArray,
    mask: MLXArray? = nil
) -> (MLXArray, MLXArray) {
    let oldState = state
    let decay: MLXArray
    if g.ndim == 2 {
        decay = expandedDimensions(g, axes: [2, 3])
    } else if g.ndim == 3 {
        decay = expandedDimensions(g, axis: -2)
    } else {
        fatalError("Unsupported gating shape \(g.shape)")
    }

    var st = state * decay
    let kvMem = (st * expandedDimensions(k, axis: -2)).sum(axis: -1)
    let delta = (v - kvMem) * expandedDimensions(beta, axis: -1)
    st = st + expandedDimensions(k, axis: -2) * expandedDimensions(delta, axis: -1)
    let y = (st * expandedDimensions(q, axis: -2)).sum(axis: -1)

    if let mask {
        let expandedMask: MLXArray
        if mask.ndim == 1 {
            expandedMask = expandedDimensions(mask, axes: [1, 2, 3])
        } else if mask.ndim == 2 {
            expandedMask = expandedDimensions(mask, axes: [2, 3])
        } else {
            expandedMask = expandedDimensions(mask, axis: -1)
        }
        st = MLX.where(expandedMask, st, oldState)
    }

    return (y, st)
}

private func qwen35GatedDeltaOps(
    q: MLXArray,
    k: MLXArray,
    v: MLXArray,
    g: MLXArray,
    beta: MLXArray,
    state: MLXArray? = nil,
    mask: MLXArray? = nil
) -> (MLXArray, MLXArray) {
    let B = q.dim(0)
    let T = q.dim(1)
    let Hk = q.dim(2)
    let Dk = q.dim(3)
    let Hv = v.dim(2)
    let Dv = v.dim(3)

    var q = q
    var k = k

    let repeatFactor = Hv / Hk
    if repeatFactor > 1 {
        q = repeated(q, count: repeatFactor, axis: -2)
        k = repeated(k, count: repeatFactor, axis: -2)
    }

    var st = state ?? MLXArray.zeros([B, Hv, Dv, Dk], dtype: q.dtype)

    var ys = [MLXArray]()
    ys.reserveCapacity(T)

    for t in 0 ..< T {
        let qT = q[0..., t]
        let kT = k[0..., t]
        let vT = v[0..., t]
        let gT = g[0..., t]
        let betaT = beta[0..., t]
        let maskT = mask == nil ? nil : mask![0..., t]

        let (y, newState) = qwen35GatedDeltaStepOps(
            q: qT, k: kT, v: vT, g: gT, beta: betaT, state: st, mask: maskT)
        ys.append(y)
        st = newState
    }

    return (MLX.stacked(ys, axis: 1), st)
}

private func qwen35GatedDeltaUpdate(
    q: MLXArray,
    k: MLXArray,
    v: MLXArray,
    a: MLXArray,
    b: MLXArray,
    aLog: MLXArray,
    dtBias: MLXArray,
    state: MLXArray? = nil,
    mask: MLXArray? = nil
) -> (MLXArray, MLXArray) {
    let beta = sigmoid(b)
    let g = computeQwen35GatedDeltaG(aLog, a, dtBias)

    let B = q.dim(0)
    let Dk = q.dim(3)
    let Hv = v.dim(2)
    let Dv = v.dim(3)

    let st = state ?? MLXArray.zeros([B, Hv, Dv, Dk], dtype: q.dtype)
    return qwen35GatedDeltaOps(q: q, k: k, v: v, g: g, beta: beta, state: st, mask: mask)
}

// MARK: - RMSNorm with Gate

final class Qwen35RMSNormGated: Module {
    @ParameterInfo(key: "weight") var weight: MLXArray
    let eps: Float

    init(dimensions: Int, eps: Float) {
        self.eps = eps
        self._weight.wrappedValue = MLXArray.ones([dimensions])
        super.init()
    }

    func callAsFunction(_ hiddenStates: MLXArray, gate: MLXArray? = nil) -> MLXArray {
        var x = MLXFast.rmsNorm(hiddenStates, weight: weight, eps: eps)
        if let gate {
            x = x * silu(gate)
        }
        return x
    }
}

// MARK: - Qwen3.5 GatedDeltaNet (linear attention, qwen3_5.py layout)
//
// Weight keys: in_proj_qkv, in_proj_z, in_proj_b, in_proj_a
// (different from qwen3_next which uses in_proj_qkvz and in_proj_ba)

final class Qwen35GatedDeltaNet: Module {
    let hiddenSize: Int
    let numVHeads: Int
    let numKHeads: Int
    let headKDim: Int
    let headVDim: Int
    let keyDim: Int
    let valueDim: Int
    let convKernelSize: Int
    let convDim: Int

    @ModuleInfo(key: "conv1d") var conv1d: Conv1d
    @ModuleInfo(key: "in_proj_qkv") var inProjQKV: Linear
    @ModuleInfo(key: "in_proj_z") var inProjZ: Linear
    @ModuleInfo(key: "in_proj_b") var inProjB: Linear
    @ModuleInfo(key: "in_proj_a") var inProjA: Linear

    @ParameterInfo(key: "dt_bias") var dtBias: MLXArray
    @ParameterInfo(key: "A_log") var aLog: MLXArray

    @ModuleInfo(key: "norm") var norm: Qwen35RMSNormGated
    @ModuleInfo(key: "out_proj") var outProj: Linear

    init(_ config: Qwen35TextConfig) {
        self.hiddenSize = config.hiddenSize
        self.numVHeads = config.linearNumValueHeads
        self.numKHeads = config.linearNumKeyHeads
        self.headKDim = config.linearKeyHeadDim
        self.headVDim = config.linearValueHeadDim
        self.keyDim = headKDim * numKHeads
        self.valueDim = headVDim * numVHeads
        self.convKernelSize = config.linearConvKernelDim
        self.convDim = keyDim * 2 + valueDim  // q, k, v only (not z)

        precondition(numVHeads % numKHeads == 0, "linear_num_value_heads must be divisible by linear_num_key_heads")

        _conv1d.wrappedValue = Conv1d(
            inputChannels: convDim,
            outputChannels: convDim,
            kernelSize: convKernelSize,
            stride: 1,
            padding: 0,
            dilation: 1,
            groups: convDim,
            bias: false
        )

        // qkv projection: outputs q, k, v (no z)
        _inProjQKV.wrappedValue = Linear(hiddenSize, keyDim * 2 + valueDim, bias: false)
        // separate z/gate projection
        _inProjZ.wrappedValue = Linear(hiddenSize, valueDim, bias: false)
        // separate beta and alpha projections (each num_v_heads)
        _inProjB.wrappedValue = Linear(hiddenSize, numVHeads, bias: false)
        _inProjA.wrappedValue = Linear(hiddenSize, numVHeads, bias: false)

        _dtBias.wrappedValue = MLXArray.ones([numVHeads])
        let a = MLXRandom.uniform(low: 0, high: 16, [numVHeads])
        _aLog.wrappedValue = log(a)

        _norm.wrappedValue = Qwen35RMSNormGated(dimensions: headVDim, eps: config.rmsNormEps)
        _outProj.wrappedValue = Linear(valueDim, hiddenSize, bias: false)

        super.init()
    }

    func callAsFunction(
        _ inputs: MLXArray,
        mask: MLXArray? = nil,
        cache: MambaCache? = nil
    ) -> MLXArray {
        let B = inputs.dim(0)
        let S = inputs.dim(1)

        // Project inputs
        var qkv = inProjQKV(inputs)  // [B, S, key_dim*2 + value_dim]
        let z = inProjZ(inputs).reshaped(B, S, numVHeads, headVDim)  // gate [B, S, Hv, Dv]
        let b = inProjB(inputs)  // beta [B, S, Hv]
        let a = inProjA(inputs)  // alpha [B, S, Hv]

        // Conv state
        let dtype = inputs.dtype
        let convState: MLXArray
        if let cacheState = cache?[0] {
            convState = cacheState
        } else {
            convState = MLXArray.zeros([B, convKernelSize - 1, convDim], dtype: dtype)
        }

        // Apply mask to qkv before conv
        if let mask {
            qkv = MLX.where(
                expandedDimensions(mask, axis: -1), qkv, MLXArray.zeros(like: qkv))
        }

        let convInput = concatenated([convState, qkv], axis: 1)
        if let cache {
            cache[0] = convInput[0..., (1 - convKernelSize)..., 0...]
        }

        let convOut = silu(conv1d(convInput))  // [B, S, conv_dim]

        // Split: q, k, v
        let convSplit = MLX.split(convOut, indices: [keyDim, 2 * keyDim], axis: -1)
        var qOut = convSplit[0].reshaped(B, S, numKHeads, headKDim)
        var kOut = convSplit[1].reshaped(B, S, numKHeads, headKDim)
        let vOut = convSplit[2].reshaped(B, S, numVHeads, headVDim)

        // Normalize q and k
        let invScale = pow(Float(headKDim), -0.5)
        qOut = (invScale * invScale) * MLXFast.rmsNorm(qOut, weight: MLXArray.mlxNone, eps: 1e-6)
        kOut = invScale * MLXFast.rmsNorm(kOut, weight: MLXArray.mlxNone, eps: 1e-6)

        // Gated delta state update
        let (out, newState) = qwen35GatedDeltaUpdate(
            q: qOut, k: kOut, v: vOut,
            a: a, b: b,
            aLog: aLog, dtBias: dtBias,
            state: cache?[1],
            mask: mask
        )

        if let cache {
            cache[1] = newState
        }

        // Gate with z and project
        let normalized = norm(out, gate: z)
        return outProj(normalized.reshaped(B, S, -1))
    }
}

// MARK: - Standard Attention (with attention output gate)
//
// Qwen3.5 uses Qwen3NextAttention: q_proj outputs 2x head_dim (queries + gate).
// Output = o_proj(attention_output * sigmoid(gate))

final class Qwen35Attention: Module {
    let attentionHeads: Int
    let kvHeads: Int
    let headDim: Int
    let scale: Float

    @ModuleInfo(key: "q_proj") var qProj: Linear
    @ModuleInfo(key: "k_proj") var kProj: Linear
    @ModuleInfo(key: "v_proj") var vProj: Linear
    @ModuleInfo(key: "o_proj") var oProj: Linear
    @ModuleInfo(key: "q_norm") var qNorm: RMSNorm
    @ModuleInfo(key: "k_norm") var kNorm: RMSNorm

    let rope: OffsetLayer

    init(_ config: Qwen35TextConfig) {
        self.attentionHeads = config.attentionHeads
        self.kvHeads = config.kvHeads
        let hd = config.headDim ?? (config.hiddenSize / config.attentionHeads)
        self.headDim = hd
        self.scale = pow(Float(hd), -0.5)

        // q_proj outputs 2x head_dim: [queries, gate] split per head
        _qProj.wrappedValue = Linear(
            config.hiddenSize, attentionHeads * hd * 2, bias: config.attentionBias)
        _kProj.wrappedValue = Linear(
            config.hiddenSize, kvHeads * hd, bias: config.attentionBias)
        _vProj.wrappedValue = Linear(
            config.hiddenSize, kvHeads * hd, bias: config.attentionBias)
        _oProj.wrappedValue = Linear(
            attentionHeads * hd, config.hiddenSize, bias: config.attentionBias)

        _qNorm.wrappedValue = RMSNorm(dimensions: hd, eps: config.rmsNormEps)
        _kNorm.wrappedValue = RMSNorm(dimensions: hd, eps: config.rmsNormEps)

        let ropeDims = max(1, Int(Float(hd) * config.partialRotaryFactor))
        self.rope = initializeRope(
            dims: ropeDims,
            base: config.ropeTheta,
            traditional: false,
            scalingConfig: config.ropeScaling,
            maxPositionEmbeddings: config.maxPositionEmbeddings
        )

        super.init()
    }

    func callAsFunction(
        _ x: MLXArray,
        mask: MLXFast.ScaledDotProductAttentionMaskMode,
        cache: KVCache?
    ) -> MLXArray {
        let B = x.dim(0)
        let L = x.dim(1)

        // Split q_proj output into queries and gate
        let qProjOut = qProj(x)
        let qSplit = qProjOut.reshaped(B, L, attentionHeads, -1).split(parts: 2, axis: -1)
        var queries = qSplit[0]
        let gate = qSplit[1].reshaped(B, L, -1)

        var keys = kProj(x)
        var values = vProj(x)

        queries = qNorm(queries).transposed(0, 2, 1, 3)
        keys = kNorm(keys.reshaped(B, L, kvHeads, -1)).transposed(0, 2, 1, 3)
        values = values.reshaped(B, L, kvHeads, -1).transposed(0, 2, 1, 3)

        if let cache {
            queries = rope(queries, offset: cache.offset)
            keys = rope(keys, offset: cache.offset)
        } else {
            queries = rope(queries, offset: 0)
            keys = rope(keys, offset: 0)
        }

        let output = attentionWithCacheUpdate(
            queries: queries,
            keys: keys,
            values: values,
            cache: cache,
            scale: scale,
            mask: mask
        )
        .transposed(0, 2, 1, 3)
        .reshaped(B, L, -1)

        // Attention output gate
        return oProj(output * sigmoid(gate))
    }
}

// MARK: - MLP (SwiGLU)

final class Qwen35MLP: Module, UnaryLayer {
    @ModuleInfo(key: "gate_proj") var gateProj: Linear
    @ModuleInfo(key: "down_proj") var downProj: Linear
    @ModuleInfo(key: "up_proj") var upProj: Linear

    init(dimensions: Int, hiddenDimensions: Int) {
        _gateProj.wrappedValue = Linear(dimensions, hiddenDimensions, bias: false)
        _downProj.wrappedValue = Linear(hiddenDimensions, dimensions, bias: false)
        _upProj.wrappedValue = Linear(dimensions, hiddenDimensions, bias: false)
        super.init()
    }

    func callAsFunction(_ x: MLXArray) -> MLXArray {
        downProj(silu(gateProj(x)) * upProj(x))
    }
}

// MARK: - Decoder Layer

final class Qwen35DecoderLayer: Module {
    let isLinear: Bool

    @ModuleInfo(key: "self_attn") var selfAttn: Qwen35Attention?
    @ModuleInfo(key: "linear_attn") var linearAttn: Qwen35GatedDeltaNet?
    @ModuleInfo(key: "input_layernorm") var inputLayerNorm: RMSNorm
    @ModuleInfo(key: "post_attention_layernorm") var postAttentionLayerNorm: RMSNorm
    @ModuleInfo(key: "mlp") var mlp: Qwen35MLP

    init(_ config: Qwen35TextConfig, layerIdx: Int) {
        self.isLinear = (layerIdx + 1) % config.fullAttentionInterval != 0

        if isLinear {
            _linearAttn.wrappedValue = Qwen35GatedDeltaNet(config)
        } else {
            _selfAttn.wrappedValue = Qwen35Attention(config)
        }

        _inputLayerNorm.wrappedValue = RMSNorm(
            dimensions: config.hiddenSize, eps: config.rmsNormEps)
        _postAttentionLayerNorm.wrappedValue = RMSNorm(
            dimensions: config.hiddenSize, eps: config.rmsNormEps)
        _mlp.wrappedValue = Qwen35MLP(
            dimensions: config.hiddenSize, hiddenDimensions: config.intermediateSize)

        super.init()
    }

    func callAsFunction(
        _ x: MLXArray,
        attentionMask: MLXFast.ScaledDotProductAttentionMaskMode,
        ssmMask: MLXArray?,
        cache: KVCache?
    ) -> MLXArray {
        let h: MLXArray
        if isLinear {
            h = linearAttn!(inputLayerNorm(x), mask: ssmMask, cache: cache as? MambaCache)
        } else {
            h = selfAttn!(inputLayerNorm(x), mask: attentionMask, cache: cache)
        }
        let r = x + h
        return r + mlp(postAttentionLayerNorm(r))
    }
}

// MARK: - Inner Model

final class Qwen35ModelInner: Module {
    @ModuleInfo(key: "embed_tokens") var embedTokens: Embedding
    fileprivate let layers: [Qwen35DecoderLayer]
    let norm: RMSNorm
    let ssmIdx: Int
    let faIdx: Int

    init(_ config: Qwen35TextConfig) {
        _embedTokens.wrappedValue = Embedding(
            embeddingCount: config.vocabularySize, dimensions: config.hiddenSize)

        self.layers = (0 ..< config.hiddenLayers).map { i in
            Qwen35DecoderLayer(config, layerIdx: i)
        }
        self.norm = RMSNorm(dimensions: config.hiddenSize, eps: config.rmsNormEps)
        self.ssmIdx = 0
        self.faIdx = config.fullAttentionInterval - 1

        super.init()
    }

    func callAsFunction(_ inputs: MLXArray, cache: [KVCache?]? = nil) -> MLXArray {
        var hiddenStates = embedTokens(inputs)

        let cacheArray = cache ?? Array(repeating: nil as KVCache?, count: layers.count)

        let faMask = createAttentionMask(h: hiddenStates, cache: cacheArray[faIdx])
        let ssmMask = createSSMMask(h: hiddenStates, cache: cacheArray[ssmIdx] as? MambaCache)

        for (i, layer) in layers.enumerated() {
            let attnMask: MLXFast.ScaledDotProductAttentionMaskMode =
                layer.isLinear ? .none : faMask
            let ssm = layer.isLinear ? ssmMask : nil
            hiddenStates = layer(
                hiddenStates, attentionMask: attnMask, ssmMask: ssm, cache: cacheArray[i])
        }

        return norm(hiddenStates)
    }
}

// MARK: - Text LM (language_model in Swift hierarchy)

final class Qwen35TextLM: Module {
    @ModuleInfo(key: "model") var model: Qwen35ModelInner
    @ModuleInfo(key: "lm_head") var lmHead: Linear?

    init(_ config: Qwen35Configuration) {
        _model.wrappedValue = Qwen35ModelInner(config.textConfig)
        if !config.tieWordEmbeddings {
            _lmHead.wrappedValue = Linear(
                config.textConfig.hiddenSize, config.textConfig.vocabularySize, bias: false)
        }
        super.init()
    }

    func callAsFunction(_ inputs: MLXArray, cache: [KVCache?]? = nil) -> MLXArray {
        let out = model(inputs, cache: cache)
        if let lmHead {
            return lmHead(out)
        } else {
            return model.embedTokens.asLinear(out)
        }
    }

    var layers: [Qwen35DecoderLayer] { model.layers }
}

// MARK: - Top-Level Model

public class Qwen35Model: Module, LLMModel, KVCacheDimensionProvider {
    public let vocabularySize: Int
    public let kvHeads: [Int]

    @ModuleInfo(key: "language_model") var languageModel: Qwen35TextLM

    private let configuration: Qwen35Configuration

    public init(_ config: Qwen35Configuration) {
        self.configuration = config
        self.vocabularySize = config.textConfig.vocabularySize
        self.kvHeads = (0 ..< config.textConfig.hiddenLayers).map { _ in
            config.textConfig.kvHeads
        }
        _languageModel.wrappedValue = Qwen35TextLM(config)
        super.init()
    }

    public func callAsFunction(_ inputs: MLXArray, cache: [KVCache]?) -> MLXArray {
        languageModel(inputs, cache: cache)
    }

    public func newCache(parameters: GenerateParameters?) -> [KVCache] {
        languageModel.layers.map { layer in
            layer.isLinear ? MambaCache() : KVCacheSimple()
        }
    }

    public func sanitize(weights: [String: MLXArray]) -> [String: MLXArray] {
        var out = [String: MLXArray]()

        for (key, value) in weights {
            // Skip vision tower and MTP weights
            if key.hasPrefix("vision_tower") || key.hasPrefix("model.visual") {
                continue
            }
            if key.contains("mtp.") {
                continue
            }

            var newKey = key
            // Remap HuggingFace weight prefixes to our module hierarchy
            if newKey.hasPrefix("model.language_model.") {
                // HuggingFace: model.language_model.* → language_model.model.*
                newKey = "language_model.model." + newKey.dropFirst("model.language_model.".count)
            } else if newKey.hasPrefix("language_model.") {
                // Already correct prefix (lm_head lives here)
                // language_model.lm_head.weight → language_model.lm_head.weight (no change)
            } else if !newKey.hasPrefix("language_model") {
                newKey = "language_model." + newKey
            }

            out[newKey] = value
        }

        // Fix conv1d weights: HuggingFace stores as [out, in, k] but MLX needs [k, in, out] → moveaxis(2,1)
        let hasMTPWeights = weights.keys.contains { $0.contains("mtp.") }
        let hasUnsanitizedConv1d = out.contains { k, v in
            k.contains("conv1d.weight") && v.dim(-1) != 1
        }
        let shouldShiftNormWeights = hasMTPWeights || hasUnsanitizedConv1d

        let normSuffixes = [
            ".input_layernorm.weight",
            ".post_attention_layernorm.weight",
            "model.norm.weight",
            ".q_norm.weight",
            ".k_norm.weight",
        ]

        if configuration.tieWordEmbeddings {
            out["language_model.lm_head.weight"] = nil
        }

        for key in Array(out.keys) {
            guard let value = out[key] else { continue }
            if key.contains("conv1d.weight") && value.dim(-1) != 1 {
                out[key] = value.movedAxis(source: 2, destination: 1)
                continue
            }
            if shouldShiftNormWeights && normSuffixes.contains(where: { key.hasSuffix($0) }) {
                if value.ndim == 1 {
                    out[key] = value + 1.0
                }
            }
        }

        return out
    }

    public var loraLayers: [Module] {
        languageModel.layers
    }
}

// MARK: - Configuration

public struct Qwen35TextConfig: Decodable, Sendable {
    var modelType: String
    var hiddenSize: Int
    var hiddenLayers: Int
    var intermediateSize: Int
    var attentionHeads: Int
    var kvHeads: Int
    var headDim: Int?
    var rmsNormEps: Float
    var vocabularySize: Int
    var maxPositionEmbeddings: Int
    var linearNumValueHeads: Int
    var linearNumKeyHeads: Int
    var linearKeyHeadDim: Int
    var linearValueHeadDim: Int
    var linearConvKernelDim: Int
    var fullAttentionInterval: Int
    var ropeTheta: Float
    var partialRotaryFactor: Float
    var ropeScaling: [String: StringOrNumber]?
    var tieWordEmbeddings: Bool
    var attentionBias: Bool

    enum CodingKeys: String, CodingKey {
        case modelType = "model_type"
        case hiddenSize = "hidden_size"
        case hiddenLayers = "num_hidden_layers"
        case intermediateSize = "intermediate_size"
        case attentionHeads = "num_attention_heads"
        case kvHeads = "num_key_value_heads"
        case headDim = "head_dim"
        case rmsNormEps = "rms_norm_eps"
        case vocabularySize = "vocab_size"
        case maxPositionEmbeddings = "max_position_embeddings"
        case linearNumValueHeads = "linear_num_value_heads"
        case linearNumKeyHeads = "linear_num_key_heads"
        case linearKeyHeadDim = "linear_key_head_dim"
        case linearValueHeadDim = "linear_value_head_dim"
        case linearConvKernelDim = "linear_conv_kernel_dim"
        case fullAttentionInterval = "full_attention_interval"
        case ropeParameters = "rope_parameters"
        case ropeScaling = "rope_scaling"
        case tieWordEmbeddings = "tie_word_embeddings"
        case attentionBias = "attention_bias"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.modelType =
            try container.decodeIfPresent(String.self, forKey: .modelType) ?? "qwen3_5_text"
        self.hiddenSize = try container.decode(Int.self, forKey: .hiddenSize)
        self.hiddenLayers = try container.decode(Int.self, forKey: .hiddenLayers)
        self.intermediateSize = try container.decode(Int.self, forKey: .intermediateSize)
        self.attentionHeads = try container.decode(Int.self, forKey: .attentionHeads)
        self.kvHeads = try container.decode(Int.self, forKey: .kvHeads)
        self.headDim = try container.decodeIfPresent(Int.self, forKey: .headDim)
        self.rmsNormEps = try container.decode(Float.self, forKey: .rmsNormEps)
        self.vocabularySize = try container.decode(Int.self, forKey: .vocabularySize)
        self.maxPositionEmbeddings =
            try container.decodeIfPresent(Int.self, forKey: .maxPositionEmbeddings) ?? 131072
        self.linearNumValueHeads = try container.decode(Int.self, forKey: .linearNumValueHeads)
        self.linearNumKeyHeads = try container.decode(Int.self, forKey: .linearNumKeyHeads)
        self.linearKeyHeadDim = try container.decode(Int.self, forKey: .linearKeyHeadDim)
        self.linearValueHeadDim = try container.decode(Int.self, forKey: .linearValueHeadDim)
        self.linearConvKernelDim = try container.decode(Int.self, forKey: .linearConvKernelDim)
        self.fullAttentionInterval =
            try container.decodeIfPresent(Int.self, forKey: .fullAttentionInterval) ?? 4
        self.tieWordEmbeddings =
            try container.decodeIfPresent(Bool.self, forKey: .tieWordEmbeddings) ?? false
        self.attentionBias =
            try container.decodeIfPresent(Bool.self, forKey: .attentionBias) ?? false

        // Extract rope params from nested rope_parameters dict
        if let ropeParams = try container.decodeIfPresent(
            [String: StringOrNumber].self, forKey: .ropeParameters)
        {
            self.ropeTheta = ropeParams["rope_theta"]?.asFloat() ?? 100_000.0
            self.partialRotaryFactor = ropeParams["partial_rotary_factor"]?.asFloat() ?? 0.25
        } else {
            self.ropeTheta = 100_000.0
            self.partialRotaryFactor = 0.25
        }
        self.ropeScaling =
            try container.decodeIfPresent([String: StringOrNumber].self, forKey: .ropeScaling)
    }
}

public struct Qwen35Configuration: Decodable, Sendable {
    var tieWordEmbeddings: Bool
    var textConfig: Qwen35TextConfig

    enum CodingKeys: String, CodingKey {
        case tieWordEmbeddings = "tie_word_embeddings"
        case textConfig = "text_config"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tieWordEmbeddings =
            try container.decodeIfPresent(Bool.self, forKey: .tieWordEmbeddings) ?? false

        // Support both nested (with text_config) and flat configs
        if container.contains(.textConfig) {
            self.textConfig = try container.decode(Qwen35TextConfig.self, forKey: .textConfig)
        } else {
            self.textConfig = try Qwen35TextConfig(from: decoder)
        }
    }
}

// MARK: - Registration

/// Register Qwen3.5 model type with the shared LLM type registry.
/// Call this once at app startup (e.g. in CLI init or server init).
public func registerQwen35ModelType() async {
    await LLMTypeRegistry.shared.registerModelType("qwen3_5") { data in
        let config = try JSONDecoder().decode(Qwen35Configuration.self, from: data)
        return Qwen35Model(config)
    }
}
