import Vision
import AppKit
import CoreImage
import WebKit

/// Vision framework OCR for text detection and recognition.
class VisionOCR {
    enum OCRError: Error, LocalizedError {
        case imageLoadFailed
        case recognitionFailed
        case noTextFound

        var errorDescription: String? {
            switch self {
            case .imageLoadFailed:
                return "Failed to load image"
            case .recognitionFailed:
                return "OCR recognition failed"
            case .noTextFound:
                return "No text detected in image"
            }
        }
    }

    /// Recognize text from an image file.
    func recognizeText(from imagePath: String) async throws -> String {
        guard let image = NSImage(contentsOfFile: imagePath),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.imageLoadFailed
        }

        return try await recognizeText(from: cgImage)
    }

    /// Recognize text from CGImage.
    func recognizeText(from cgImage: CGImage) async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(throwing: OCRError.recognitionFailed)
                    return
                }

                let text = observations.compactMap { observation in
                    observation.topCandidates(1).first?.string
                }.joined(separator: "\n")

                if text.isEmpty {
                    continuation.resume(throwing: OCRError.noTextFound)
                } else {
                    continuation.resume(returning: text)
                }
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-US", "zh-Hans", "zh-Hant", "ja-JA"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Recognize text from NSImage.
    func recognizeText(from nsImage: NSImage) async throws -> String {
        guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw OCRError.imageLoadFailed
        }
        return try await recognizeText(from: cgImage)
    }

    /// Detect text regions in an image (returns bounding boxes).
    func detectTextRegions(from cgImage: CGImage) async throws -> [VNRecognizedTextObservation] {
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }

                continuation.resume(returning: observations)
            }

            request.recognitionLevel = .accurate

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Preprocess image for better OCR results.
    func preprocessImage(_ image: NSImage) -> NSImage {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return image
        }

        let ciImage = CIImage(cgImage: cgImage)

        // Apply contrast enhancement and sharpening
        let filter = CIFilter(name: "CIPhotoEffectMono")
        filter?.setValue(ciImage, forKey: kCIInputImageKey)

        guard let outputImage = filter?.outputImage,
              let context = CIContext(options: nil),
              let processedCGImage = context.createCGImage(outputImage, from: outputImage.extent) else {
            return image
        }

        return NSImage(cgImage: processedCGImage, size: image.size)
    }
}

/// WKWebView extension for capturing and OCR'ing web content.
extension VisionOCR {
    /// Capture screenshot from WKWebView and perform OCR.
    func ocrWebView(_ webView: WKWebView) async throws -> String {
        return try await withCheckedThrowingContinuation { continuation in
            webView.takeSnapshot(with: nil) { image, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let image = image else {
                    continuation.resume(throwing: OCRError.imageLoadFailed)
                    return
                }

                Task {
                    do {
                        let text = try await self.recognizeText(from: image)
                        continuation.resume(returning: text)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
}
