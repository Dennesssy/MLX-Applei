import AppKit

/// A floating glass-style toolbar using NSVisualEffectView with blur material.
class FloatingGlassToolbar: NSVisualEffectView {
    private let contentView = NSView()
    private let searchField: NSSearchField
    private let titleLabel: NSTextField

    var onSearch: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        searchField = NSSearchField()
        titleLabel = NSTextField(labelWithString: "WkNNview")

        super.init(frame: frameRect)
        setupToolbar()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupToolbar() {
        // Glass effect with content blend material
        material = .contentBlendMaterial
        blendingMode = .behindWindow
        isEmphasized = true

        wantsLayer = true
        layer?.cornerRadius = 22
        layer?.masksToBounds = true

        // Subtle border
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor

        // Title label
        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = NSColor.labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Search field
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        // Add subviews
        addSubview(titleLabel)
        addSubview(searchField)

        setupConstraints()
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            searchField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            searchField.centerYAnchor.constraint(equalTo: centerYAnchor),
            searchField.widthAnchor.constraint(equalToConstant: 200)
        ])
    }

    func updateTitle(_ title: String) {
        titleLabel.stringValue = title
    }
}

extension FloatingGlassToolbar: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSearch?(searchField.stringValue)
            return true
        }
        return false
    }
}
