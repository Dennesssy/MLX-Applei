import AppKit

/// Direction enum for navigation pills.
enum NavigationDirection {
    case back
    case forward
}

/// A pill-shaped navigation button with glass effect.
class NavigationPillButton: NSButton {
    private let direction: NavigationDirection
    private let glassView: NSVisualEffectView
    private let iconView: NSImageView

    var onClick: (() -> Void)?

    init(direction: NavigationDirection) {
        self.direction = direction
        glassView = NSVisualEffectView()
        iconView = NSImageView()

        super.init(frame: .zero)
        setupPill()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupPill() {
        // Button configuration
        isBordered = false
        contentTintColor = .labelColor

        // Glass effect
        glassView.material = .hudWindow
        glassView.blendingMode = .behindWindow
        glassView.wantsLayer = true
        glassView.layer?.cornerRadius = 16
        glassView.layer?.masksToBounds = true

        // Icon based on direction
        let symbolName = direction == .back ? "chevron.left" : "chevron.right"
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: direction == .back ? "Back" : "Forward")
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
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20)
        ])

        // Set pill size
        let width: CGFloat = direction == .back ? 80 : 80
        setFrameSize(NSSize(width: width, height: 32))

        // Action
        target = self
        action = #selector(clicked)
    }

    @objc private func clicked() {
        onClick?()
    }
}
