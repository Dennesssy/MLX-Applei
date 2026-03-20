import CoreML
import CoreImage
import Foundation

/// Encodes a raw image into visual token embeddings using the Qwen3-VL CoreML vision encoder.
///
/// Output: (1, 196, 2560) float32 — 196 visual tokens at 2560-dim LLM embedding space.
/// The compiled .mlmodelc is cached in ~/Library/Caches/iApplei/ after first use.
final class VisionEncoder {

    // MARK: - Constants

    static let inputWidth  = 448
    static let inputHeight = 448
    static let outputTokens = 196
    static let outputDims   = 2560

    // MARK: - State

    private let model: MLModel
    private let mlpackagePath: String

    // MARK: - Init

    /// Load vision encoder from a .mlpackage path.
    /// Compiles on first call; subsequent calls use the cached .mlmodelc.
    init(mlpackagePath: String) throws {
        self.mlpackagePath = mlpackagePath

        let sourceURL = URL(fileURLWithPath: mlpackagePath)
        guard FileManager.default.fileExists(atPath: mlpackagePath) else {
            throw VisionEncoderError.modelNotFound(mlpackagePath)
        }

        // Use cached .mlmodelc if available, otherwise compile
        let compiledURL = try VisionEncoder.compiledModelURL(for: sourceURL)

        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine

        self.model = try MLModel(contentsOf: compiledURL, configuration: config)
    }

    // MARK: - Encoding

    /// Encode an image file into visual token embeddings.
    ///
    /// - Parameter imageURL: Path to any image format supported by CoreImage (JPEG, PNG, HEIC, etc.)
    /// - Returns: MLMultiArray of shape [1, 196, 2560] float32
    func encode(imageURL: URL) throws -> MLMultiArray {
        let pixels = try preprocessImage(at: imageURL)
        return try runInference(pixels: pixels)
    }

    /// Encode a CGImage into visual token embeddings.
    func encode(cgImage: CGImage) throws -> MLMultiArray {
        let pixels = try preprocessCGImage(cgImage)
        return try runInference(pixels: pixels)
    }

    // MARK: - Preprocessing

    /// Resize image to 448×448 and normalize to float32 [0, 1] in CHW order.
    /// Output MLMultiArray shape: [1, 3, 448, 448]
    private func preprocessImage(at url: URL) throws -> MLMultiArray {
        guard let ciImage = CIImage(contentsOf: url) else {
            throw VisionEncoderError.imageLoadFailed(url.path)
        }
        let context = CIContext()
        let scale = CGAffineTransform(
            scaleX: CGFloat(VisionEncoder.inputWidth)  / ciImage.extent.width,
            y:      CGFloat(VisionEncoder.inputHeight) / ciImage.extent.height
        )
        let resized = ciImage.transformed(by: scale)

        guard let cgImage = context.createCGImage(
            resized,
            from: CGRect(x: 0, y: 0,
                         width: VisionEncoder.inputWidth,
                         height: VisionEncoder.inputHeight)
        ) else {
            throw VisionEncoderError.imageResizeFailed
        }
        return try preprocessCGImage(cgImage)
    }

    private func preprocessCGImage(_ cgImage: CGImage) throws -> MLMultiArray {
        let W = VisionEncoder.inputWidth
        let H = VisionEncoder.inputHeight

        // Render to RGBA8 bitmap
        var pixels = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: W, height: H,
            bitsPerComponent: 8,
            bytesPerRow: W * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw VisionEncoderError.imageResizeFailed
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: W, height: H))

        // Pack into [1, 3, 448, 448] float32, normalized to [0, 1]
        let array = try MLMultiArray(
            shape: [1, 3, NSNumber(value: H), NSNumber(value: W)],
            dataType: .float32
        )
        let ptr = array.dataPointer.bindMemory(to: Float32.self, capacity: 3 * H * W)

        for y in 0..<H {
            for x in 0..<W {
                let idx = (y * W + x) * 4
                ptr[0 * H * W + y * W + x] = Float32(pixels[idx])     / 255.0  // R
                ptr[1 * H * W + y * W + x] = Float32(pixels[idx + 1]) / 255.0  // G
                ptr[2 * H * W + y * W + x] = Float32(pixels[idx + 2]) / 255.0  // B
            }
        }
        return array
    }

    // MARK: - Inference

    private func runInference(pixels: MLMultiArray) throws -> MLMultiArray {
        let inputProvider = try MLDictionaryFeatureProvider(
            dictionary: ["pixel_values": pixels]
        )
        let output = try model.prediction(from: inputProvider)

        guard let features = output.featureValue(for: "image_features")?.multiArrayValue else {
            throw VisionEncoderError.missingOutput
        }
        return features  // [1, 196, 2560]
    }

    // MARK: - Compiled Model Cache

    private static func compiledModelURL(for sourceURL: URL) throws -> URL {
        let cacheDir = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        )[0].appendingPathComponent("iApplei/models")

        try FileManager.default.createDirectory(
            at: cacheDir, withIntermediateDirectories: true
        )

        let compiledName = sourceURL.deletingPathExtension().lastPathComponent + ".mlmodelc"
        let cachedURL = cacheDir.appendingPathComponent(compiledName)

        // Check if source is newer than cache
        let needsCompile: Bool
        if FileManager.default.fileExists(atPath: cachedURL.path) {
            let srcMod = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path))?[.modificationDate] as? Date
            let cchMod = (try? FileManager.default.attributesOfItem(atPath: cachedURL.path))?[.modificationDate] as? Date
            needsCompile = srcMod.map { src in cchMod.map { src > $0 } ?? true } ?? true
        } else {
            needsCompile = true
        }

        if needsCompile {
            let tmpURL = try MLModel.compileModel(at: sourceURL)
            _ = try FileManager.default.replaceItemAt(cachedURL, withItemAt: tmpURL)
        }

        return cachedURL
    }
}

// MARK: - Errors

enum VisionEncoderError: Error, LocalizedError {
    case modelNotFound(String)
    case imageLoadFailed(String)
    case imageResizeFailed
    case missingOutput

    var errorDescription: String? {
        switch self {
        case .modelNotFound(let path):
            return "Vision encoder not found at: \(path)"
        case .imageLoadFailed(let path):
            return "Failed to load image: \(path)"
        case .imageResizeFailed:
            return "Failed to resize image to 448×448"
        case .missingOutput:
            return "CoreML model did not return 'image_features' output"
        }
    }
}
