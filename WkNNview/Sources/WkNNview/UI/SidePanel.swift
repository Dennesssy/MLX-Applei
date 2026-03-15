import AppKit

/// Side panel for sessions with NSCollectionView.
class SidePanel: NSView {
    private let collectionView: NSCollectionView
    private let headerView: NSView
    private let titleLabel: NSTextField
    private let closeButton: NSButton
    private let addSessionButton: NSButton

    var sessions: [SessionItem] = [] {
        didSet {
            collectionView.reloadData()
        }
    }

    var onSessionSelect: ((SessionItem) -> Void)?
    var onSessionClose: ((SessionItem) -> Void)?
    var onAddSession: (() -> Void)?
    var onClose: (() -> Void)?

    private var dataSource: NSCollectionViewDiffableDataSource<Section, SessionItem>?

    enum Section {
        case main
    }

    override init(frame frameRect: NSRect) {
        collectionView = NSCollectionView()
        headerView = NSView()
        titleLabel = NSTextField(labelWithString: "Sessions")
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")!, target: nil, action: nil)
        addSessionButton = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: "Add")!, target: nil, action: nil)

        super.init(frame: frameRect)
        setupPanel()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupPanel() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95).cgColor

        // Header
        headerView.wantsLayer = true
        headerView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerView)

        // Title - small font
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Close button
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.contentTintColor = .labelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        // Add session button
        addSessionButton.bezelStyle = .inline
        addSessionButton.isBordered = false
        addSessionButton.contentTintColor = .labelColor
        addSessionButton.target = self
        addSessionButton.action = #selector(addSessionClicked)
        addSessionButton.translatesAutoresizingMaskIntoConstraints = false

        headerView.addSubview(titleLabel)
        headerView.addSubview(closeButton)
        headerView.addSubview(addSessionButton)

        // Collection view
        collectionView.backgroundColors = [.clear]
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.register(SessionCell.self, forItemWithIdentifier: SessionCell.identifier)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collectionView)

        setupConstraints()
        setupDataSource()
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: topAnchor),
            headerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 32),

            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),

            addSessionButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -36),
            addSessionButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            addSessionButton.widthAnchor.constraint(equalToConstant: 24),
            addSessionButton.heightAnchor.constraint(equalToConstant: 24),

            closeButton.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -8),
            closeButton.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 24),

            collectionView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func setupDataSource() {
        dataSource = NSCollectionViewDiffableDataSource<Section, SessionItem>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            guard let cell = collectionView.makeItem(
                withIdentifier: SessionCell.identifier,
                for: indexPath
            ) as? SessionCell else {
                fatalError("Unable to dequeue SessionCell")
            }
            cell.configure(with: item)
            cell.onClose = { [weak self] in
                self?.onSessionClose?(item)
            }
            return cell
        }

        applySnapshot()
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, SessionItem>()
        snapshot.appendSections([.main])
        snapshot.appendItems(sessions)
        dataSource?.apply(snapshot, animatingDifferences: true)
    }

    @objc private func closeClicked() {
        onClose?()
    }

    @objc private func addSessionClicked() {
        onAddSession?()
    }

    // MARK: - Panel Animation

    func show(animated: Bool = true) {
        if animated {
            SpringAnimation.slideIn(self, from: .right, duration: 0.3)
        } else {
            isHidden = false
        }
    }

    func hide(animated: Bool = true, completion: (() -> Void)? = nil) {
        if animated {
            SpringAnimation.animate(duration: 0.25) {
                self.frame.origin.x = self.superview?.frame.width ?? 0
            } completion: {
                self.isHidden = true
                completion?()
            }
        } else {
            isHidden = true
            completion?()
        }
    }
}

extension SidePanel: NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        for indexPath in indexPaths {
            let item = sessions[indexPath.item]
            onSessionSelect?(item)
        }
        collectionView.deselectAll(nil)
    }
}

extension SidePanel: NSCollectionViewDataSource {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        return sessions.count
    }
}

/// Session item model.
struct SessionItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let url: String
    let favicon: Data?
    let lastVisited: Date
    let tabCount: Int
    var isPinned: Bool

    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: lastVisited, relativeTo: Date())
    }
}

/// Session cell view.
class SessionCell: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("SessionCell")

    private let containerView = NSView()
    private let faviconView: NSImageView
    private let titleLabel: NSTextField
    private let urlLabel: NSTextField
    private let metaLabel: NSTextField
    private let closeButton: NSButton

    var onClose: (() -> Void)?

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        faviconView = NSImageView()
        titleLabel = NSTextField(labelWithString: "")
        urlLabel = NSTextField(labelWithString: "")
        metaLabel = NSTextField(labelWithString: "")
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")!, target: nil, action: nil)

        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        // Container with hover effect
        containerView.wantsLayer = true
        containerView.layer?.cornerRadius = 8
        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)

        // Favicon - small
        faviconView.imageScaling = .scaleProportionallyDown
        faviconView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(faviconView)

        // Title - small font for space
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.isBezeled = false
        titleLabel.drawsBackground = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(titleLabel)

        // URL - smaller, secondary color
        urlLabel.font = NSFont.systemFont(ofSize: 10, weight: .regular)
        urlLabel.textColor = .secondaryLabelColor
        urlLabel.isBezeled = false
        urlLabel.drawsBackground = false
        urlLabel.lineBreakMode = .byTruncatingTail
        urlLabel.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(urlLabel)

        // Meta (date, tab count)
        metaLabel.font = NSFont.systemFont(ofSize: 9, weight: .regular)
        metaLabel.textColor = .tertiaryLabelColor
        metaLabel.isBezeled = false
        metaLabel.drawsBackground = false
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(metaLabel)

        // Close button
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(closeButton)

        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            containerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),

            faviconView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 8),
            faviconView.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            faviconView.widthAnchor.constraint(equalToConstant: 20),
            faviconView.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: faviconView.trailingAnchor, constant: 8),
            titleLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),

            urlLabel.leadingAnchor.constraint(equalTo: faviconView.trailingAnchor, constant: 8),
            urlLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            urlLabel.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),

            metaLabel.leadingAnchor.constraint(equalTo: faviconView.trailingAnchor, constant: 8),
            metaLabel.topAnchor.constraint(equalTo: urlLabel.bottomAnchor, constant: 2),
            metaLabel.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -6),

            closeButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -6),
            closeButton.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 20),
            closeButton.heightAnchor.constraint(equalToConstant: 20)
        ])

        // Hover tracking
        let trackingArea = NSTrackingArea(
            rect: view.bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        view.addTrackingArea(trackingArea)
    }

    func configure(with item: SessionItem) {
        titleLabel.stringValue = item.title
        urlLabel.stringValue = item.url
        metaLabel.stringValue = "\(item.tabCount) tabs • \(item.formattedDate)"

        if let faviconData = item.favicon,
           let image = NSImage(data: faviconData) {
            faviconView.image = image
        } else {
            faviconView.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        containerView.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.1).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        containerView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func closeClicked() {
        onClose?()
    }
}
