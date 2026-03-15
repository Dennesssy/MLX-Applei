import AppKit

/// Welcome screen shown before authentication with search functionality.
class WelcomeView: NSView {
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField
    private let searchField: NSSearchField
    private let authButton: NSButton
    private let glassContainer: NSVisualEffectView

    var onSearch: ((String) -> Void)?
    var onAuthenticate: (() -> Void)?

    override init(frame frameRect: NSRect) {
        titleLabel = NSTextField(labelWithString: "Welcome to WkNNview")
        subtitleLabel = NSTextField(labelWithString: "Sign in with passkey to get started")
        searchField = NSSearchField()
        authButton = NSButton(title: "Sign in with Passkey", target: nil, action: nil)
        glassContainer = NSVisualEffectView()

        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true

        // Glass container background
        glassContainer.material = .contentBlendMaterial
        glassContainer.blendingMode = .behindWindow
        glassContainer.wantsLayer = true
        glassContainer.layer?.cornerRadius = 24
        glassContainer.layer?.masksToBounds = true
        glassContainer.layer?.borderWidth = 0.5
        glassContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        glassContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassContainer)

        // Title
        titleLabel.font = NSFont.systemFont(ofSize: 28, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Subtitle
        subtitleLabel.font = NSFont.systemFont(ofSize: 14, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.isBezeled = false
        subtitleLabel.drawsBackground = false
        subtitleLabel.alignment = .center
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Search field (hidden until authenticated)
        searchField.placeholderString = "Search with Gemini AI..."
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isHidden = true

        // Auth button
        authButton.bezelStyle = .rounded
        authButton.target = self
        authButton.action = #selector(authClicked)
        authButton.translatesAutoresizingMaskIntoConstraints = false

        // Add subviews
        addSubview(titleLabel)
        addSubview(subtitleLabel)
        addSubview(searchField)
        addSubview(authButton)

        setupConstraints()
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            // Glass container fills view
            glassContainer.topAnchor.constraint(equalTo: topAnchor),
            glassContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            // Title (top-center)
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),

            // Subtitle (below title)
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            subtitleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),

            // Auth button (center)
            authButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            authButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            authButton.widthAnchor.constraint(equalToConstant: 200),
            authButton.heightAnchor.constraint(equalToConstant: 36),

            // Search field (below auth, hidden initially)
            searchField.topAnchor.constraint(equalTo: authButton.bottomAnchor, constant: 16),
            searchField.centerXAnchor.constraint(equalTo: centerXAnchor),
            searchField.widthAnchor.constraint(equalToConstant: 300)
        ])
    }

    @objc private func authClicked() {
        onAuthenticate?()
    }

    func showSearch() {
        authButton.isHidden = true
        subtitleLabel.isHidden = true
        searchField.isHidden = false
    }
}

extension WelcomeView: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSearch?(searchField.stringValue)
            return true
        }
        return false
    }
}
