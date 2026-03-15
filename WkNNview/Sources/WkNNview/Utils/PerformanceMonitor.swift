import AppKit
import Foundation

/// Performance monitoring and optimization.
class PerformanceMonitor: ObservableObject {
    @Published private(set) var memoryUsage: Int64 = 0
    @Published private(set) var cpuUsage: Double = 0
    @Published private(set) var frameRate: Double = 60.0
    @Published private(set) var tabCount: Int = 0

    private var displayLink: CVDisplayLink?
    private var lastFrameTime: CFTimeInterval = 0
    private var frameCount: Int = 0

    /// Shared instance.
    static let shared = PerformanceMonitor()

    private init() {
        startMonitoring()
    }

    deinit {
        stopMonitoring()
    }

    private func startMonitoring() {
        // Memory monitoring
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateMemoryUsage()
        }

        // Frame rate monitoring
        setupDisplayLink()
    }

    private func stopMonitoring() {
        if let displayLink = displayLink {
            CVDisplayLinkStop(displayLink)
        }
    }

    private func updateMemoryUsage() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4

        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }

        if kerr == KERN_SUCCESS {
            memoryUsage = Int64(info.resident_size)
        }
    }

    private func setupDisplayLink() {
        var displayLink: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&displayLink)

        guard let link = displayLink else { return }

        let callback: CVDisplayLinkOutputCallback = { _, _, _, _, _, userInfo -> CVReturn in
            guard let userInfo = userInfo else { return kCVReturnSuccess }

            let monitor = Unmanaged<PerformanceMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            monitor.frameCount += 1

            return kCVReturnSuccess
        }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(link, callback, userInfo)
        CVDisplayLinkStart(link)

        self.displayLink = link

        // Calculate FPS every second
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.frameRate = Double(self.frameCount)
            self.frameCount = 0
        }
    }

    // MARK: - Optimization

    /// Trigger garbage collection (if available).
    func collectGarbage() {
        // Force JavaScript garbage collection
        // This is a hint to the system
        malloc_trim(0)
    }

    /// Reduce memory pressure.
    func reduceMemoryPressure() {
        // Clear caches
        URLCache.shared.removeAllCachedResponses()

        // Collect garbage
        collectGarbage()
    }

    /// Get memory warning level.
    var memoryWarningLevel: MemoryWarningLevel {
        let totalMemory = ProcessInfo.processInfo.physicalMemory
        let usagePercent = Double(memoryUsage) / Double(totalMemory) * 100

        if usagePercent > 80 {
            return .critical
        } else if usagePercent > 60 {
            return .warning
        } else {
            return .normal
        }
    }
}

enum MemoryWarningLevel {
    case normal
    case warning
    case critical
}

/// Visual performance overlay.
class PerformanceOverlay: NSView {
    private let statsLabel: NSTextField
    private var monitor: PerformanceMonitor

    init() {
        monitor = PerformanceMonitor.shared
        statsLabel = NSTextField(labelWithString: "")
        statsLabel.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
        statsLabel.textColor = .secondaryLabelColor

        super.init(frame: .zero)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        layer?.cornerRadius = 4

        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statsLabel)

        NSLayoutConstraint.activate([
            statsLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            statsLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            statsLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            statsLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        ])

        // Update stats
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updateStats()
        }
    }

    private func updateStats() {
        let memoryMB = Double(monitor.memoryUsage) / 1024 / 1024
        statsLabel.stringValue = String(format: "CPU: %.1f%%  FPS: %.0f  Mem: %.1f MB",
                                        monitor.cpuUsage,
                                        monitor.frameRate,
                                        memoryMB)
    }

    func toggle() {
        isHidden.toggle()
    }
}

/// Image optimization utilities.
enum ImageOptimizer {
    /// Decode image on background thread.
    static func decode(data: Data, completion: @escaping (NSImage?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let image = NSImage(data: data)
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    /// Resize image to fit.
    static func resize(_ image: NSImage, to size: NSSize) -> NSImage {
        let resized = NSImage(size: size)
        resized.lockFocus()

        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .copy,
                   fraction: 1.0)

        resized.unlockFocus()
        return resized
    }

    /// Compress image.
    static func compress(_ image: NSImage, quality: CGFloat = 0.8) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let bitmap = NSBitmapImageRep(cgImage: cgImage) else {
            return nil
        }

        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}

/// Lazy loading image view.
class LazyImageView: NSImageView {
    private var imageTask: Task<Void, Never>?
    private var placeholderImage: NSImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    private func setupView() {
        imageScaling = .scaleProportionallyDown
    }

    /// Load image asynchronously.
    func loadImage(from url: URL, placeholder: NSImage? = nil) {
        self.placeholderImage = placeholder
        self.image = placeholder

        imageTask?.cancel()

        imageTask = Task {
            do {
                let (data, _) = try await WkNNActors.network.fetch(url: url)

                if !Task.isCancelled {
                    await MainActor.run {
                        ImageOptimizer.decode(data: data) { image in
                            self.image = image
                        }
                    }
                }
            } catch {
                print("Failed to load image: \(error)")
            }
        }
    }

    /// Cancel pending load.
    func cancelLoad() {
        imageTask?.cancel()
        imageTask = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        if window == nil {
            cancelLoad()
        }
    }
}

/// Background color optimized for readability.
enum OptimizedColors {
    /// Primary background - easy on eyes.
    static let primaryBackground = NSColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1.0)

    /// Secondary background - subtle contrast.
    static let secondaryBackground = NSColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1.0)

    /// Tertiary background - for floating elements.
    static let tertiaryBackground = NSColor(red: 0.92, green: 0.92, blue: 0.93, alpha: 1.0)

    /// Text color - high contrast but not harsh.
    static let primaryText = NSColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1.0)

    /// Secondary text - reduced emphasis.
    static let secondaryText = NSColor(red: 0.4, green: 0.4, blue: 0.4, alpha: 1.0)

    /// Accent color - Apple-style blue.
    static let accent = NSColor.systemBlue

    /// Success color.
    static let success = NSColor.systemGreen

    /// Warning color.
    static let warning = NSColor.systemOrange

    /// Error color.
    static let error = NSColor.systemRed
}

/// Typography constants for consistent small fonts.
enum Typography {
    /// Tiny - for metadata.
    static let tiny = NSFont.systemFont(ofSize: 9, weight: .regular)

    /// Small - for secondary text.
    static let small = NSFont.systemFont(ofSize: 10, weight: .regular)

    /// Regular - for body text.
    static let regular = NSFont.systemFont(ofSize: 11, weight: .regular)

    /// Medium - for emphasis.
    static let medium = NSFont.systemFont(ofSize: 11, weight: .medium)

    /// Title - for headings.
    static let title = NSFont.systemFont(ofSize: 13, weight: .semibold)

    /// Large title.
    static let largeTitle = NSFont.systemFont(ofSize: 16, weight: .bold)

    /// Monospaced - for code.
    static let mono = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
}
