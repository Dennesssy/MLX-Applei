//
//  GLM4MoELiteFixed.swift
//  AppleI
//
//  Fixed GLM4MoELite implementation with embed_q/unembed_out support
//  Based on mlx-lm Python implementation
//

import Foundation
import MLX
import MLXLMCommon
import MLXNN

// MARK: - MultiLinear Layer

/// A linear layer that operates per-head, used in the attention module
/// Shape: [numHeads, outputDims, inputDims]
class MultiLinear: Module {
    @ParameterInfo(key: "weight") var weight: MLXArray

    let numHeads: Int
    let inputDims: Int
    let outputDims: Int

    init(inputDims: Int, outputDims: Int, numHeads: Int) {
        self.numHeads = numHeads
        self.inputDims = inputDims
        self.outputDims = outputDims

        let scale = sqrt(1.0 / Float(inputDims))
        _weight.wrappedValue = MLXRandom.uniform(
            low: -scale,
            high: scale,
            [numHeads, outputDims, inputDims]
        )
        super.init()
    }

    func callAsFunction(_ x: MLXArray) -> MLXArray {
        // x shape: [B, numHeads, L, inputDims]
        // weight shape: [numHeads, outputDims, inputDims]
        // output shape: [B, numHeads, L, outputDims]
        return matmul(x, weight.swappedAxes(-1, -2))
    }
}

// MARK: - Fixed Attention with embed_q/unembed_out

class GLM4MoELiteAttentionFixed: Module {
    let config: GLM4MoELiteConfigurationFixed
    let hiddenSize: Int
    let numHeads: Int
    let maxPositionEmbeddings: Int
    let ropeTheta: Float
    let qLoraRank: Int?
    let qkRopeHeadDim: Int
    let kvLoraRank: Int
    let vHeadDim: Int
    let qkNopeHeadDim: Int
    let qHeadDim: Int
    var scale: Float

    let rope: RoPE

    // Q projection (with optional LoRA)
    @ModuleInfo(key: "q_proj") var qProj: Linear?
    @ModuleInfo(key: "q_a_proj") var qAProj: Linear?
    @ModuleInfo(key: "q_a_layernorm") var qALayerNorm: RMSNorm?
    @ModuleInfo(key: "q_b_proj") var qBProj: Linear?

    // KV projection
    @ModuleInfo(key: "kv_a_proj_with_mqa") var kvAProjWithMqa: Linear
    @ModuleInfo(key: "kv_a_layernorm") var kvALayerNorm: RMSNorm

    // Multi-head linear layers (the fix!)
    @ModuleInfo(key: "embed_q") var embedQ: MultiLinear
    @ModuleInfo(key: "unembed_out") var unembedOut: MultiLinear

    @ModuleInfo(key: "o_proj") var oProj: Linear

    init(_ config: GLM4MoELiteConfigurationFixed) {
        self.config = config
        self.hiddenSize = config.hiddenSize
        self.numHeads = config.attentionHeads
        self.maxPositionEmbeddings = config.maxPositionEmbeddings
        self.ropeTheta = config.ropeTheta
        self.qLoraRank = config.qLoraRank
        self.qkRopeHeadDim = config.qkRopeHeadDim
        self.kvLoraRank = config.kvLoraRank
        self.vHeadDim = config.vHeadDim
        self.qkNopeHeadDim = config.qkNopeHeadDim
        self.qHeadDim = config.qkNopeHeadDim + config.qkRopeHeadDim
        self.scale = pow(Float(qHeadDim), -0.5)

        // Q projection
        if let qLoraRank = config.qLoraRank {
            _qAProj.wrappedValue = Linear(hiddenSize, qLoraRank, bias: config.attentionBias)
            _qALayerNorm.wrappedValue = RMSNorm(dimensions: qLoraRank, eps: config.rmsNormEps)
            _qBProj.wrappedValue = Linear(qLoraRank, numHeads * qHeadDim, bias: false)
        } else {
            _qProj.wrappedValue = Linear(hiddenSize, numHeads * qHeadDim, bias: false)
        }

        // KV projection
        _kvAProjWithMqa.wrappedValue = Linear(
            hiddenSize,
            kvLoraRank + qkRopeHeadDim,
            bias: config.attentionBias
        )
        _kvALayerNorm.wrappedValue = RMSNorm(dimensions: kvLoraRank, eps: config.rmsNormEps)

        // Multi-head linear layers (embed_q and unembed_out)
        _embedQ.wrappedValue = MultiLinear(
            inputDims: qkNopeHeadDim,
            outputDims: kvLoraRank,
            numHeads: numHeads
        )
        _unembedOut.wrappedValue = MultiLinear(
            inputDims: kvLoraRank,
            outputDims: vHeadDim,
            numHeads: numHeads
        )

        _oProj.wrappedValue = Linear(numHeads * vHeadDim, hiddenSize, bias: config.attentionBias)

        // RoPE scaling
        if let ropeScaling = config.ropeScaling,
           let mscaleAllDim = ropeScaling["mscale_all_dim"]?.asFloat(),
           let scalingFactor = ropeScaling["factor"]?.asFloat(),
           mscaleAllDim != 0,
           scalingFactor > 1 {
            let s = 0.1 * mscaleAllDim * log(scalingFactor) + 1.0
            self.scale = self.scale * s * s
        }

        self.rope = RoPE(dimensions: qkRopeHeadDim, traditional: true, base: ropeTheta)

        super.init()
    }

    func callAsFunction(
        _ x: MLXArray,
        mask: MLXFast.ScaledDotProductAttentionMaskMode,
        cache: KVCache?
    ) -> MLXArray {
        let B = x.dim(0)
        let L = x.dim(1)

        // Q projection
        var q: MLXArray
        if qLoraRank == nil {
            q = qProj!(x)
        } else {
            q = qBProj!(qALayerNorm!(qAProj!(x)))
        }

        q = q.reshaped(B, L, numHeads, qHeadDim).transposed(0, 2, 1, 3)
        let splitQ = split(q, indices: [qkNopeHeadDim], axis: -1)
        let qNope = splitQ[0]
        var qPe = splitQ[1]

        // KV projection
        let compressedKv = kvAProjWithMqa(x)
        let splitKv = split(compressedKv, indices: [kvLoraRank], axis: -1)
        let kvLatent = kvALayerNorm(splitKv[0])
        var kPe = splitKv[1].reshaped(B, L, 1, qkRopeHeadDim).transposed(0, 2, 1, 3)

        // Apply RoPE
        let offset = cache?.offset ?? 0
        qPe = rope(qPe, offset: offset)
        kPe = rope(kPe, offset: offset)

        // Expand kPe for all heads
        kPe = repeated(kPe, count: numHeads, axis: 1)

        // Use embed_q to project qNope to latent space
        let qNopeProj = embedQ(qNope)  // [B, numHeads, L, kvLoraRank]

        // Build keys from latent + position encoding
        let kvLatentExpanded = expandedDimensions(kvLatent, axis: 1)  // [B, 1, L, kvLoraRank]
        let kvLatentBroadcast = broadcast(kvLatentExpanded, to: [B, numHeads, L, kvLoraRank])
        let keys = concatenated([kvLatentBroadcast, kPe], axis: -1)  // [B, numHeads, L, kvLoraRank + qkRopeHeadDim]

        // Queries combine projected qNope with position encoding
        let queries = concatenated([qNopeProj, qPe], axis: -1)  // [B, numHeads, L, kvLoraRank + qkRopeHeadDim]

        // Values are just the latent representation
        let values = kvLatentBroadcast  // [B, numHeads, L, kvLoraRank]

        // Attention
        var output = MLXFast.scaledDotProductAttention(
            queries: queries,
            keys: keys,
            values: values,
            scale: scale,
            mask: mask
        )

        // Use unembed_out to project from latent space to value space
        output = unembedOut(output)  // [B, numHeads, L, vHeadDim]

        // Reshape and project output
        output = output.transposed(0, 2, 1, 3).reshaped(B, L, -1)
        return oProj(output)
    }
}

// MARK: - Configuration (same as original)

public struct GLM4MoELiteConfigurationFixed: Codable, Sendable {
    var modelType: String
    var vocabularySize: Int
    var hiddenSize: Int
    var intermediateSize: Int
    var moeIntermediateSize: Int
    var hiddenLayers: Int
    var attentionHeads: Int
    var kvHeads: Int
    var nSharedExperts: Int?
    var nRoutedExperts: Int?
    var routedScalingFactor: Float
    var kvLoraRank: Int
    var qLoraRank: Int?
    var qkRopeHeadDim: Int
    var qkNopeHeadDim: Int
    var vHeadDim: Int
    var topkMethod: String
    var scoringFunc: String
    var normTopkProb: Bool
    var nGroup: Int
    var topkGroup: Int
    var numExpertsPerTok: Int
    var moeLayerFreq: Int
    var firstKDenseReplace: Int
    var maxPositionEmbeddings: Int
    var rmsNormEps: Float
    var ropeTheta: Float
    var ropeScaling: [String: StringOrNumber]?
    var attentionBias: Bool
    var numNextnPredictLayers: Int

    enum CodingKeys: String, CodingKey {
        case modelType = "model_type"
        case vocabularySize = "vocab_size"
        case hiddenSize = "hidden_size"
        case intermediateSize = "intermediate_size"
        case moeIntermediateSize = "moe_intermediate_size"
        case hiddenLayers = "num_hidden_layers"
        case attentionHeads = "num_attention_heads"
        case kvHeads = "num_key_value_heads"
        case nSharedExperts = "n_shared_experts"
        case nRoutedExperts = "n_routed_experts"
        case routedScalingFactor = "routed_scaling_factor"
        case kvLoraRank = "kv_lora_rank"
        case qLoraRank = "q_lora_rank"
        case qkRopeHeadDim = "qk_rope_head_dim"
        case qkNopeHeadDim = "qk_nope_head_dim"
        case vHeadDim = "v_head_dim"
        case topkMethod = "topk_method"
        case scoringFunc = "scoring_func"
        case normTopkProb = "norm_topk_prob"
        case nGroup = "n_group"
        case topkGroup = "topk_group"
        case numExpertsPerTok = "num_experts_per_tok"
        case moeLayerFreq = "moe_layer_freq"
        case firstKDenseReplace = "first_k_dense_replace"
        case maxPositionEmbeddings = "max_position_embeddings"
        case rmsNormEps = "rms_norm_eps"
        case ropeTheta = "rope_theta"
        case ropeScaling = "rope_scaling"
        case attentionBias = "attention_bias"
        case numNextnPredictLayers = "num_nextn_predict_layers"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.modelType = try container.decode(String.self, forKey: .modelType)
        self.vocabularySize = try container.decode(Int.self, forKey: .vocabularySize)
        self.hiddenSize = try container.decode(Int.self, forKey: .hiddenSize)
        self.intermediateSize = try container.decode(Int.self, forKey: .intermediateSize)
        self.moeIntermediateSize = try container.decode(Int.self, forKey: .moeIntermediateSize)
        self.hiddenLayers = try container.decode(Int.self, forKey: .hiddenLayers)
        self.attentionHeads = try container.decode(Int.self, forKey: .attentionHeads)
        self.kvHeads = try container.decode(Int.self, forKey: .kvHeads)
        self.nSharedExperts = try container.decodeIfPresent(Int.self, forKey: .nSharedExperts)
        self.nRoutedExperts = try container.decodeIfPresent(Int.self, forKey: .nRoutedExperts)
        self.routedScalingFactor = try container.decode(Float.self, forKey: .routedScalingFactor)
        self.kvLoraRank = try container.decode(Int.self, forKey: .kvLoraRank)
        self.qLoraRank = try container.decodeIfPresent(Int.self, forKey: .qLoraRank)
        self.qkRopeHeadDim = try container.decode(Int.self, forKey: .qkRopeHeadDim)
        self.qkNopeHeadDim = try container.decode(Int.self, forKey: .qkNopeHeadDim)
        self.vHeadDim = try container.decode(Int.self, forKey: .vHeadDim)
        self.topkMethod = try container.decodeIfPresent(String.self, forKey: .topkMethod) ?? "noaux_tc"
        self.scoringFunc = try container.decodeIfPresent(String.self, forKey: .scoringFunc) ?? "sigmoid"
        self.normTopkProb = try container.decodeIfPresent(Bool.self, forKey: .normTopkProb) ?? true
        self.nGroup = try container.decodeIfPresent(Int.self, forKey: .nGroup) ?? 1
        self.topkGroup = try container.decodeIfPresent(Int.self, forKey: .topkGroup) ?? 1
        self.numExpertsPerTok = try container.decodeIfPresent(Int.self, forKey: .numExpertsPerTok) ?? 4
        self.moeLayerFreq = try container.decodeIfPresent(Int.self, forKey: .moeLayerFreq) ?? 1
        self.firstKDenseReplace = try container.decodeIfPresent(Int.self, forKey: .firstKDenseReplace) ?? 1
        self.maxPositionEmbeddings = try container.decode(Int.self, forKey: .maxPositionEmbeddings)
        self.rmsNormEps = try container.decode(Float.self, forKey: .rmsNormEps)
        self.ropeTheta = try container.decode(Float.self, forKey: .ropeTheta)
        self.ropeScaling = try container.decodeIfPresent([String: StringOrNumber].self, forKey: .ropeScaling)
        self.attentionBias = try container.decode(Bool.self, forKey: .attentionBias)
        self.numNextnPredictLayers = try container.decodeIfPresent(Int.self, forKey: .numNextnPredictLayers) ?? 1
    }
}
