import AppKit

/// Apple Intelligence button with SF Symbol sparkle in a floating glass circle.
class AppleIntelligenceButton: NSButton {
    private let glassView: NSVisualEffectView
    private let iconView: NSImageView
    private let gradientLayer: CAGradientLayer

    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        glassView = NSVisualEffectView()
        iconView = NSImageView()
        gradientLayer = CAGradientLayer()

        super.init(frame: frameRect)
        setupButton()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupButton() {
        // Button configuration
        isBordered = false

        // Glass effect circle
        glassView.material = .contentBlendMaterial
        glassView.blendingMode = .behindWindow
        glassView.wantsLayer = true
        glassView.layer?.cornerRadius = 28
        glassView.layer?.masksToBounds = true

        // Iridescent gradient background (Apple Intelligence style)
        gradientLayer.colors = [
            NSColor.systemPink.withAlphaComponent(0.3).cgColor,
            NSColor.systemPurple.withAlphaComponent(0.3).cgColor,
            NSColor.systemBlue.withAlphaComponent(0.3).cgColor
        ]
        gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        gradientLayer.frame = NSRect(x: 0, y: 0, width: 56, height: 56)
        glassView.layer?.insertSublayer(gradientLayer, at: 0)

        // SF Symbol sparkle icon
        iconView.image = NSImage(systemSymbolName: "sparkle", accessibilityDescription: "Apple Intelligence")
        iconView.contentTintColor = .labelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Add icon to glass view
        glassView.addSubview(iconView)

        // Glass view constraints
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)

        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.centerXAnchor.constraint(equalTo: glassView.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: glassView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Set circle size
        setFrameSize(NSSize(width: 56, height: 56))

        // Action
        target = self
        action = #selector(clicked)

        // Hover effect
        trackArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
    }

    private var trackArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackArea {
            removeTrackingArea(area)
        }
        trackArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.pointingHand.push()
        gradientLayer.opacity = 0.8
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.pop()
        gradientLayer.opacity = 0.5
    }

    @objc private func clicked() {
        onClick?()
    }
}
