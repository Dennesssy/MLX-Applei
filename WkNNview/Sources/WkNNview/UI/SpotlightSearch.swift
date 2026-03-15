import AppKit

/// Spotlight-style search bar with autosuggestions.
class SpotlightSearch: NSView {
    private let glassContainer: NSVisualEffectView
    private let searchField: NSSearchField
    private let iconView: NSImageView
    private let suggestionsView: SuggestionsView
    private let resultsScrollView: NSScrollView

    var onSearch: ((String) -> Void)?
    var onSuggestionSelect: ((Suggestion) -> Void)?
    var onTextChange: ((String) -> Void)?

    private var suggestions: [Suggestion] = []
    private var isShowingSuggestions = false

    override init(frame frameRect: NSRect) {
        glassContainer = NSVisualEffectView()
        searchField = NSSearchField()
        iconView = NSImageView()
        suggestionsView = SuggestionsView()
        resultsScrollView = NSScrollView()

        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        wantsLayer = true

        // Glass container
        glassContainer.material = .hudWindow
        glassContainer.blendingMode = .behindWindow
        glassContainer.wantsLayer = true
        glassContainer.layer?.cornerRadius = 16
        glassContainer.layer?.masksToBounds = true
        glassContainer.layer?.borderWidth = 1
        glassContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor

        // Shadow for floating effect
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 20
        layer?.shadowOffset = NSSize(width: 0, height: 10)

        // Search icon
        iconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")
        iconView.contentTintColor = .secondaryLabelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Search field
        searchField.focusRingType = .none
        searchField.bezelStyle = .none
        searchField.drawsBackground = false
        searchField.font = NSFont.systemFont(ofSize: 24, weight: .regular)
        searchField.placeholderString = "Search..."
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        // Suggestions view
        suggestionsView.translatesAutoresizingMaskIntoConstraints = false
        suggestionsView.onSelect = { [weak self] suggestion in
            self?.onSuggestionSelect?(suggestion)
            self?.hideSuggestions()
        }

        // Results scroll view
        resultsScrollView.hasVerticalScroller = true
        resultsScrollView.autohidesScrollers = true
        resultsScrollView.documentView = suggestionsView
        resultsScrollView.translatesAutoresizingMaskIntoConstraints = false

        // Add subviews
        glassContainer.addSubview(iconView)
        glassContainer.addSubview(searchField)
        addSubview(glassContainer)
        addSubview(resultsScrollView)

        setupConstraints()

        // Hide results initially
        resultsScrollView.isHidden = true
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            // Glass container (centered, large)
            glassContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            glassContainer.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -50),
            glassContainer.widthAnchor.constraint(equalToConstant: 600),
            glassContainer.heightAnchor.constraint(equalToConstant: 64),

            // Search icon (left side)
            iconView.leadingAnchor.constraint(equalTo: glassContainer.leadingAnchor, constant: 16),
            iconView.centerYAnchor.constraint(equalTo: glassContainer.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),

            // Search field (fills glass container)
            searchField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: glassContainer.trailingAnchor, constant: -16),
            searchField.centerYAnchor.constraint(equalTo: glassContainer.centerYAnchor),
            searchField.heightAnchor.constraint(equalToConstant: 40),

            // Results scroll view (below glass container)
            resultsScrollView.topAnchor.constraint(equalTo: glassContainer.bottomAnchor, constant: 8),
            resultsScrollView.centerXAnchor.constraint(equalTo: centerXAnchor),
            resultsScrollView.widthAnchor.constraint(equalTo: glassContainer.widthAnchor),
            resultsScrollView.heightAnchor.constraint(lessThanOrEqualToConstant: 400)
        ])
    }

    /// Update suggestions list.
    func updateSuggestions(_ suggestions: [Suggestion]) {
        self.suggestions = suggestions
        suggestionsView.suggestions = suggestions

        if suggestions.isEmpty {
            hideSuggestions()
        } else {
            showSuggestions()
        }
    }

    private func showSuggestions() {
        guard !isShowingSuggestions else { return }
        isShowingSuggestions = true
        resultsScrollView.isHidden = false
        animator().alphaValue = 1
    }

    private func hideSuggestions() {
        guard isShowingSuggestions else { return }
        isShowingSuggestions = false
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            resultsScrollView.animator().alphaValue = 0
        }, completionHandler: {
            self.resultsScrollView.isHidden = true
        })
    }

    /// Set search text programmatically.
    func setSearchText(_ text: String) {
        searchField.stringValue = text
    }

    /// Clear search.
    func clear() {
        searchField.stringValue = ""
        hideSuggestions()
    }

    /// Focus the search field.
    func focus() {
        window?.makeFirstResponder(searchField)
    }
}

extension SpotlightSearch: NSSearchFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        onTextChange?(searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSearch?(searchField.stringValue)
            return true
        }
        return false
    }

    func searchFieldDidStartSearching(_ sender: NSSearchField) {
        if !suggestions.isEmpty {
            showSuggestions()
        }
    }

    func searchFieldDidCancelSearching(_ sender: NSSearchField) {
        hideSuggestions()
    }
}

/// Suggestion model.
struct Suggestion: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String?
    let icon: String?
    let type: SuggestionType

    enum SuggestionType {
        case app
        case file
        case folder
        case web
        case action
        case ai
    }
}

/// Internal suggestions list view.
private class SuggestionsView: NSView {
    var suggestions: [Suggestion] = [] {
        didSet {
            rebuildViews()
        }
    }

    var onSelect: ((Suggestion) -> Void)?

    private var itemViews: [SuggestionItemView] = []
    private var selectedIndex = -1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func rebuildViews() {
        // Remove old views
        itemViewViews.forEach { $0.removeFromSuperview() }
        itemViewViews.removeAll()

        // Create new views
        for (index, suggestion) in suggestions.enumerated() {
            let itemView = SuggestionItemView(suggestion: suggestion)
            itemView.onClick = { [weak self] in
                self?.onSelect?(suggestion)
            }
            itemView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(itemView)
            itemViewViews.append(itemView)
        }

        setupLayout()
    }

    private func setupLayout() {
        var topAnchor = topAnchor

        for itemView in itemViewViews {
            NSLayoutConstraint.activate([
                itemView.leadingAnchor.constraint(equalTo: leadingAnchor),
                itemView.trailingAnchor.constraint(equalTo: trailingAnchor),
                itemView.topAnchor.constraint(equalTo: topAnchor),
                itemView.heightAnchor.constraint(equalToConstant: 52)
            ])
            topAnchor = itemView.bottomAnchor
        }

        frame = NSRect(x: 0, y: 0, width: frame.width, height: CGFloat(itemViewViews.count) * 52)
    }

    private var itemViewViews: [SuggestionItemView] = []
}

/// Individual suggestion item view.
private class SuggestionItemView: NSView {
    private let iconView: NSImageView
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField
    private let hoverLayer: CALayer

    var onClick: (() -> Void)?

    init(suggestion: Suggestion) {
        iconView = NSImageView()
        titleLabel = NSTextField(labelWithString: suggestion.title)
        subtitleLabel = NSTextField(labelWithString: suggestion.subtitle ?? "")
        hoverLayer = CALayer()

        super.init(frame: .zero)
        setupView(suggestion: suggestion)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView(suggestion: Suggestion) {
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true

        // Hover layer
        hoverLayer.backgroundColor = NSColor.white.withAlphaComponent(0.1).cgColor
        hoverLayer.cornerRadius = 8
        hoverLayer.isHidden = true
        layer?.addSublayer(hoverLayer)

        // Icon
        if let iconName = suggestion.icon {
            iconView.image = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)
        } else {
            iconView.image = defaultIcon(for: suggestion.type)
        }
        iconView.contentTintColor = .labelColor
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Title
        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Subtitle
        subtitleLabel.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.isBezeled = false
        subtitleLabel.drawsBackground = false
        subtitleLabel.stringValue = suggestion.subtitle ?? ""
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Add subviews
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(subtitleLabel)

        setupConstraints()

        // Track hover
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)

        // Click handler
        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(clicked))
        addGestureRecognizer(clickGesture)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            subtitleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 12),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            subtitleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12)
        ])
    }

    private func defaultIcon(for type: Suggestion.SuggestionType) -> NSImage? {
        switch type {
        case .app: return NSImage(systemSymbolName: "app.badge", accessibilityDescription: nil)
        case .file: return NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
        case .folder: return NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        case .web: return NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        case .action: return NSImage(systemSymbolName: "bolt", accessibilityDescription: nil)
        case .ai: return NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hoverLayer.isHidden = false
        NSCursor.pointingHand.push()
    }

    override func mouseExited(with event: NSEvent) {
        hoverLayer.isHidden = true
        NSCursor.pop()
    }

    @objc private func clicked() {
        onClick?()
    }
}
