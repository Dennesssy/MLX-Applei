import Metal
import MetalKit
import CoreImage
import AppKit

/// GPU-accelerated renderer using Metal and Core Image.
class GPURenderer {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let ciContext: CIContext
    private let metalDevice: MTLDevice

    enum RenderError: Error, LocalizedError {
        case metalNotAvailable
        case textureCreationFailed

        var errorDescription: String? {
            switch self {
            case .metalNotAvailable:
                return "Metal is not available on this device"
            case .textureCreationFailed:
                return "Failed to create Metal texture"
            }
        }
    }

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw RenderError.metalNotAvailable
        }

        guard let queue = device.makeCommandQueue() else {
            throw RenderError.metalNotAvailable
        }

        self.device = device
        self.commandQueue = queue
        self.metalDevice = device

        // Core Image context with Metal
        self.ciContext = CIContext(mtlDevice: device, options: [
            .useSoftwareRenderer: false,
            .highQualityDownsample: true
        ])
    }

    /// Check if Metal is available.
    static var isMetalAvailable: Bool {
        return MTLCreateSystemDefaultDevice() != nil
    }

    /// Get Metal device info.
    var deviceInfo: String {
        return device.name
    }

    /// Apply Core Image filter to an image.
    func applyFilter(_ image: NSImage, filterName: String, parameters: [String: Any] = [:]) async throws -> NSImage {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw RenderError.textureCreationFailed
        }

        let ciImage = CIImage(cgImage: cgImage)

        guard let filter = CIFilter(name: filterName) else {
            throw RenderError.textureCreationFailed
        }

        filter.setValue(ciImage, forKey: kCIInputImageKey)

        for (key, value) in parameters {
            filter.setValue(value, forKey: key)
        }

        guard let outputImage = filter.outputImage else {
            throw RenderError.textureCreationFailed
        }

        return try await render(ciImage: outputImage)
    }

    /// Render CI image to NSImage.
    private func render(ciImage: CIImage) async throws -> NSImage {
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let cgImage = self.ciContext.createCGImage(ciImage, from: ciImage.extent) else {
                    continuation.resume(throwing: RenderError.textureCreationFailed)
                    return
                }

                let nsImage = NSImage(cgImage: cgImage, size: NSSize(
                    width: ciImage.extent.width,
                    height: ciImage.extent.height
                ))
                continuation.resume(returning: nsImage)
            }
        }
    }

    /// Apply blur effect.
    func applyBlur(_ image: NSImage, radius: CGFloat = 10) async throws -> NSImage {
        return try await applyFilter(image, filterName: "CIGaussianBlur", parameters: [
            "inputRadius": radius
        ])
    }

    /// Apply sharpening.
    func applySharpen(_ image: NSImage, sharpness: CGFloat = 0.5) async throws -> NSImage {
        return try await applyFilter(image, filterName: "CIUnsharpMask", parameters: [
            "inputRadius": 2.0,
            "inputIntensity": sharpness
        ])
    }

    /// Apply color adjustment.
    func applyColorAdjust(_ image: NSImage, brightness: CGFloat = 1.0, contrast: CGFloat = 1.0, saturation: CGFloat = 1.0) async throws -> NSImage {
        return try await applyFilter(image, filterName: "CIColorControls", parameters: [
            "inputBrightness": brightness - 1.0,
            "inputContrast": contrast,
            "inputSaturation": saturation
        ])
    }

    /// Apply glass/glassmorphism effect.
    func applyGlassEffect(_ image: NSImage) async throws -> NSImage {
        // Combine blur with slight brightness boost
        let blurred = try await applyBlur(image, radius: 15)
        return try await applyColorAdjust(blurred, brightness: 1.1, contrast: 1.05, saturation: 1.1)
    }

    /// Batch process multiple images.
    func batchProcess(_ images: [NSImage], filterName: String, parameters: [String: Any] = [:]) async throws -> [NSImage] {
        return try await withThrowingTaskGroup(of: NSImage.self, returning: [NSImage].self) { group in
            for image in images {
                group.addTask {
                    return try await self.applyFilter(image, filterName: filterName, parameters: parameters)
                }
            }

            var results: [NSImage] = []
            for try await result in group {
                results.append(result)
            }
            return results
        }
    }

    /// Create a Metal texture from NSImage.
    func createTexture(from image: NSImage) throws -> MTLTexture {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw RenderError.textureCreationFailed
        }

        let width = cgImage.width
        let height = cgImage.height

        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead, .shaderWrite]

        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            throw RenderError.textureCreationFailed
        }

        // Create CGImage context with Metal texture
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let bitsPerComponent = 8

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            throw RenderError.textureCreationFailed
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let data = context.data else {
            throw RenderError.textureCreationFailed
        }

        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: data,
            bytesPerRow: bytesPerRow
        )

        return texture
    }
}

/// Metal view for real-time GPU rendering.
class MetalView: MTKView {
    private var renderer: GPURenderer?
    private var currentImage: NSImage?

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device ?? MTLCreateSystemDefaultDevice())
        setupView()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        device = MTLCreateSystemDefaultDevice()
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isPaused = true // Only render when needed
        enableSetNeedsDisplay = true
        framebufferOnly = true

        do {
            renderer = try GPURenderer()
        } catch {
            print("Failed to initialize GPU renderer: \(error)")
        }
    }

    func render(image: NSImage) {
        currentImage = image
        draw()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard let renderer = renderer,
              let image = currentImage,
              let descriptor = currentDrawable?.texture.descriptor else {
            return
        }

        do {
            let texture = try renderer.createTexture(from: image)
            // In a full implementation, you'd render the texture to the drawable here
        } catch {
            print("Render error: \(error)")
        }
    }
}
