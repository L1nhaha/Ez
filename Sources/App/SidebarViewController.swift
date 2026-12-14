import AppKit

final class SidebarItem {
    enum Kind {
        case group
        case folder
    }

    let title: String
    let kind: Kind
    let url: URL?
    let symbolName: String?
    var count: Int = 0

    init(title: String, kind: Kind, url: URL? = nil, symbolName: String? = nil) {
        self.title = title
        self.kind = kind
        self.url = url
        self.symbolName = symbolName
    }
}

final class SidebarBadgeCell: NSTableCellView {
    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.font = .systemFont(ofSize: 13)
        titleField.lineBreakMode = .byTruncatingTail
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        countLabel.textColor = .tertiaryLabelColor
        countLabel.alignment = .right

        addSubview(iconView)
        addSubview(titleField)
        addSubview(countLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleField.trailingAnchor, constant: 6),
            countLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 14)
        ])
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    func configure(title: String, icon: NSImage?, count: Int) {
        titleField.stringValue = title
        iconView.image = icon
        countLabel.stringValue = "\(count)"
    }
}

final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onSelectFolder: ((URL) -> Void)?

    private let outlineView = NSOutlineView()
    private let scrollView = NSScrollView()
    private let headerLabel = NSTextField(labelWithString: "收藏")
    private var rootItems: [SidebarItem] = []
    private var folderItems: [SidebarItem] = []

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        column.resizingMask = .autoresizingMask
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.rowHeight = 28
        outlineView.indentationPerLevel = 12
        outlineView.style = .sourceList
        outlineView.selectionHighlightStyle = .regular
        outlineView.floatsGroupRows = false
        outlineView.autoresizesOutlineColumn = true
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.focusRingType = .none
        outlineView.backgroundColor = .clear

        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        headerLabel.font = .systemFont(ofSize: 11, weight: .medium)
        headerLabel.textColor = .secondaryLabelColor
        view.addSubview(headerLabel)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            headerLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            headerLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            headerLabel.heightAnchor.constraint(equalToConstant: 18),
            scrollView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        buildItems()
        outlineView.reloadData()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appBecameActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func appBecameActive() {
        refreshCounts()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refreshCounts()
    }

    private func buildItems() {
        let manager = FileManager.default
        let favorites: [(String, FileManager.SearchPathDirectory, String)] = [
            ("桌面", .desktopDirectory, "desktopcomputer"),
            ("文稿", .documentDirectory, "doc.text"),
            ("下载", .downloadsDirectory, "arrow.down.circle")
        ]

        var favoriteItems: [SidebarItem] = []
        for (title, directory, symbol) in favorites {
            guard let url = manager.urls(for: directory, in: .userDomainMask).first else { continue }
            let item = SidebarItem(title: title, kind: .folder, url: url, symbolName: symbol)
            favoriteItems.append(item)
        }

        rootItems = favoriteItems
        folderItems = favoriteItems
    }

    func refreshCounts() {
        for item in folderItems {
            guard let url = item.url else { continue }
            DispatchQueue.global(qos: .utility).async { [weak self, weak item] in
                let urls = (try? FileManager.default.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                )) ?? []
                let count = urls.filter { ArchiveFormat.isArchive($0) }.count
                DispatchQueue.main.async {
                    guard let self, let item else { return }
                    item.count = count
                    let row = self.outlineView.row(forItem: item)
                    if row >= 0 {
                        self.outlineView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                    }
                }
            }
        }
    }

    func clearSelection() {
        outlineView.deselectAll(nil)
    }

    func selectFolder(_ url: URL) {
        guard let item = folderItems.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) else { return }
        let row = outlineView.row(forItem: item)
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
    }

    // MARK: - Outline view

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? rootItems.count : 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        rootItems[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { true }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 28 }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("SidebarBadgeCell")
        let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? SidebarBadgeCell ?? {
            let newCell = SidebarBadgeCell()
            newCell.identifier = identifier
            return newCell
        }()

        let icon: NSImage?
        if let url = item.url {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            icon = UI.symbol(item.symbolName ?? "folder", size: 15)
        }
        icon?.size = NSSize(width: 16, height: 16)
        cell.configure(title: item.title, icon: icon, count: item.count)
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard outlineView.selectedRow >= 0,
              let item = outlineView.item(atRow: outlineView.selectedRow) as? SidebarItem,
              let url = item.url else { return }
        onSelectFolder?(url)
    }
}
