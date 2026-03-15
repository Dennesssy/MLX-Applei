import AppKit

/// Direction enum for arrow buttons.
enum ArrowDirection {
    case up
    case down
}

/// A circular floating arrow button with glass effect.
class ArrowButton: NSButton {
    private let direction: ArrowDirection
    private let glassView: NSVisualEffectView
    private let iconView: NSImageView

    var onClick: (() -> Void)?

    init(direction: ArrowDirection) {
        self.direction = direction
        glassView = NSVisualEffectView()
        iconView = NSImageView()

        super.init(frame: .zero)
        setupButton()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupButton() {
        // Button configuration
        isBordered = false
        contentTintColor = .labelColor

        // Glass effect circle
        glassView.material = .contentBlendMaterial
        glassView.blendingMode = .behindWindow
        glassView.wantsLayer = true
        glassView.layer?.cornerRadius = 24
        glassView.layer?.masksToBounds = true
        glassView.layer?.borderWidth = 0.5
        glassView.layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor

        // Icon based on direction
        let symbolName = direction == .up ? "arrow.up" : "arrow.down"
        let accessibilityLabel = direction == .up ? "Scroll Up" : "Scroll Down"
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)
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
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24)
        ])

        // Set circle size
        setFrameSize(NSSize(width: 48, height: 48))

        // Action
        target = self
        action = #selector(clicked)
    }

    @objc private func clicked() {
        onClick?()
    }
}
