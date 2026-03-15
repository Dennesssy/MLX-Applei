import AppKit

/// Floating toolbar with dropdown tabs and spring animations.
class FloatingToolbar: NSVisualEffectView {
    private let containerView = NSView()
    private let titleLabel: NSTextField
    private let tabPopup: NSPopUpButton
    private let searchField: NSSearchField
    private let actionButtonsStack: NSStackView

    var onSearch: ((String) -> Void)?
    var onTabSelect: ((Int) -> Void)?
    var onAction: ((ToolbarAction) -> Void)?

    private var tabs: [TabInfo] = []
    private var activeTabIndex = 0

    enum ToolbarAction {
        case back
        case forward
        case refresh
        case share
        case addTab
        case closeTab(Int)
    }

    override init(frame frameRect: NSRect) {
        titleLabel = NSTextField(labelWithString: "WkNNview")
        tabPopup = NSPopUpButton(title: "", target: nil, action: nil)
        searchField = NSSearchField()
        actionButtonsStack = NSStackView()

        super.init(frame: frameRect)
        setupToolbar()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupToolbar() {
        // Glass effect
        material = .contentBlendMaterial
        blendingMode = .behindWindow
        isEmphasized = true

        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor

        // Container
        containerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(containerView)

        // Title label - small font for space efficiency
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Tab popup button - compact style
        tabPopup.bezelStyle = .rounded
        tabPopup.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        tabPopup.target = self
        tabPopup.action = #selector(tabSelected(_:))
        tabPopup.translatesAutoresizingMaskIntoConstraints = false

        // Search field - compact
        searchField.focusRingType = .none
        searchField.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        // Action buttons
        setupActionButtons()

        // Add subviews
        containerView.addSubview(titleLabel)
        containerView.addSubview(tabPopup)
        containerView.addSubview(searchField)
        containerView.addSubview(actionButtonsStack)

        setupConstraints()
    }

    private func setupActionButtons() {
        actionButtonsStack.orientation = .horizontal
        actionButtonsStack.spacing = 4
        actionButtonsStack.translatesAutoresizingMaskIntoConstraints = false

        let actions: [(String, ToolbarAction)] = [
            ("chevron.left", .back),
            ("chevron.right", .forward),
            ("arrow.clockwise", .refresh),
            ("square.and.arrow.up", .share),
            ("plus", .addTab)
        ]

        for (symbolName, action) in actions {
            let button = NSButton(image: NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)!, target: self, action: #selector(actionClicked(_:)))
            button.bezelStyle = .inline
            button.isBordered = false
            button.contentTintColor = .labelColor
            button.tag = action.hashValue
            actionButtonsStack.addArrangedSubview(button)
        }
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            containerView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            containerView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            containerView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            titleLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),

            tabPopup.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 12),
            tabPopup.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            tabPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),

            searchField.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            searchField.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            searchField.widthAnchor.constraint(equalToConstant: 240),

            actionButtonsStack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            actionButtonsStack.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)
        ])
    }

    // MARK: - Tab Management

    /// Add a new tab.
    func addTab(title: String, url: String? = nil, animated: Bool = true) {
        let tab = TabInfo(id: tabs.count, title: title, url: url)
        tabs.append(tab)

        tabPopup.addItem(withTitle: title, action: nil, keyEquivalent: "")
        tabPopup.lastItem?.tag = tab.id

        if animated {
            SpringAnimation.animate {
                self.layoutSubtreeIfNeeded()
            }
        }
    }

    /// Remove a tab.
    func removeTab(at index: Int, animated: Bool = true) {
        guard index >= 0 && index < tabs.count else { return }

        if animated {
            SpringAnimation.animate {
                self.tabs.remove(at: index)
                self.tabPopup.removeItem(at: index)
                self.layoutSubtreeIfNeeded()
            }
        } else {
            tabs.remove(at: index)
            tabPopup.removeItem(at: index)
        }

        onTabSelect?(activeTabIndex)
    }

    /// Update tab title.
    func updateTab(at index: Int, title: String) {
        guard index >= 0 && index < tabs.count else { return }
        tabs[index].title = title

        if index < tabPopup.numberOfItems {
            tabPopup.item(at: index)?.title = title
        }
    }

    /// Set active tab.
    func setActiveTab(_ index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        activeTabIndex = index
        tabPopup.selectItem(at: index)
        onTabSelect?(index)
    }

    /// Get current tab info.
    var currentTab: TabInfo? {
        guard activeTabIndex >= 0 && activeTabIndex < tabs.count else { return nil }
        return tabs[activeTabIndex]
    }

    // MARK: - Actions

    @objc private func tabSelected(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        activeTabIndex = index
        onTabSelect?(index)
    }

    @objc private func actionClicked(_ sender: NSButton) {
        guard let action = ToolbarAction(rawValue: sender.tag) else { return }
        onAction?(action)
    }

    func updateTitle(_ title: String) {
        titleLabel.stringValue = title
    }
}

extension FloatingToolbar: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSearch?(searchField.stringValue)
            return true
        }
        return false
    }
}

/// Tab information.
struct TabInfo: Identifiable, Hashable {
    let id: Int
    var title: String
    var url: String?
    var favicon: Data?
    var lastVisited: Date = Date()
}
