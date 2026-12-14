import AppKit
import QuickLookUI
import UniformTypeIdentifiers

struct BrowserExtractionRequest {
    let archiveURL: URL
    let password: String?
    let entryPaths: [String]?
    let snapshot: ArchiveSnapshot
    let selectedNodeCount: Int
}

final class ArchiveOutlineView: NSOutlineView {
    var onSpace: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 {
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }
}

final class ArchiveNameCell: NSTableCellView {
    let iconView = NSImageView()
    let titleField = NSTextField(labelWithString: "")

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
        titleField.font = .systemFont(ofSize: 12.5)
        titleField.lineBreakMode = .byTruncatingMiddle
        addSubview(iconView)
        addSubview(titleField)
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(name: String, icon: NSImage?, encrypted: Bool) {
        titleField.stringValue = name
        iconView.image = icon
        titleField.textColor = encrypted ? .labelColor : .labelColor
    }
}

final class ArchiveTextCell: NSTableCellView {
    let valueField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        valueField.translatesAutoresizingMaskIntoConstraints = false
        valueField.font = .systemFont(ofSize: 12)
        valueField.textColor = .secondaryLabelColor
        valueField.lineBreakMode = .byTruncatingTail
        addSubview(valueField)
        NSLayoutConstraint.activate([
            valueField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            valueField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            valueField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
}

final class ArchiveBrowserViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    var onExtract: ((BrowserExtractionRequest) -> Void)?
    var onStateChange: (() -> Void)?
    var onArchiveLoaded: ((ArchiveSnapshot) -> Void)?
    var onRevealArchive: ((URL) -> Void)?
    var onError: ((String) -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private(set) var archiveURL: URL?
    private(set) var snapshot: ArchiveSnapshot?
    private(set) var password: String?
    private var roots: [ArchiveNode] = []
    private var nodesByPath: [String: ArchiveNode] = [:]
    private var searchQuery = ""
    private var sortKey: SortKey = .name
    private var sortAscending = true

    private let outlineView = ArchiveOutlineView()
    private let scrollView = NSScrollView()
    private let statusLeft = NSTextField(labelWithString: "")
    private let statusRight = NSTextField(labelWithString: "")
    private let archiveNameLabel = NSTextField(labelWithString: "")
    private let archivePathLabel = NSTextField(labelWithString: "")
    private let archiveIcon = NSImageView()
    private let revealButton = NSButton()
    private let loadingOverlay = NSView()
    private let loadingSpinner = NSProgressIndicator()
    private let loadingLabel = NSTextField(labelWithString: "正在读取压缩包…")
    private let emptyLabel = NSTextField(labelWithString: "这个压缩包是空的")
    private let contextMenu = NSMenu()
    private var iconCache: [String: NSImage] = [:]

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        archiveIcon.translatesAutoresizingMaskIntoConstraints = false
        archiveIcon.imageScaling = .scaleProportionallyUpOrDown
        archiveNameLabel.translatesAutoresizingMaskIntoConstraints = false
        archiveNameLabel.font = .systemFont(ofSize: 14, weight: .medium)
        archiveNameLabel.lineBreakMode = .byTruncatingMiddle
        archivePathLabel.translatesAutoresizingMaskIntoConstraints = false
        archivePathLabel.font = .systemFont(ofSize: 11)
        archivePathLabel.textColor = .secondaryLabelColor
        archivePathLabel.lineBreakMode = .byTruncatingMiddle

        revealButton.translatesAutoresizingMaskIntoConstraints = false
        revealButton.bezelStyle = .inline
        revealButton.title = "在 Finder 中显示"
        revealButton.image = UI.symbol("arrow.up.forward.app", size: 12)
        revealButton.imagePosition = .imageLeading
        revealButton.font = .systemFont(ofSize: 11.5)
        revealButton.target = self
        revealButton.action = #selector(revealArchiveTapped)

        header.addSubview(archiveIcon)
        header.addSubview(archiveNameLabel)
        header.addSubview(archivePathLabel)
        header.addSubview(revealButton)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 48),
            archiveIcon.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            archiveIcon.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            archiveIcon.widthAnchor.constraint(equalToConstant: 26),
            archiveIcon.heightAnchor.constraint(equalToConstant: 26),
            archiveNameLabel.leadingAnchor.constraint(equalTo: archiveIcon.trailingAnchor, constant: 9),
            archiveNameLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            archiveNameLabel.trailingAnchor.constraint(lessThanOrEqualTo: revealButton.leadingAnchor, constant: -12),
            archivePathLabel.leadingAnchor.constraint(equalTo: archiveNameLabel.leadingAnchor),
            archivePathLabel.topAnchor.constraint(equalTo: archiveNameLabel.bottomAnchor, constant: 1),
            archivePathLabel.trailingAnchor.constraint(lessThanOrEqualTo: revealButton.leadingAnchor, constant: -12),
            revealButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            revealButton.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])

        configureTable()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        view.addSubview(scrollView)

        let statusBar = NSView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusBar)
        statusLeft.translatesAutoresizingMaskIntoConstraints = false
        statusLeft.font = .systemFont(ofSize: 11)
        statusLeft.textColor = .secondaryLabelColor
        statusRight.translatesAutoresizingMaskIntoConstraints = false
        statusRight.font = .systemFont(ofSize: 11)
        statusRight.textColor = .secondaryLabelColor
        statusRight.alignment = .right
        statusBar.addSubview(statusLeft)
        statusBar.addSubview(statusRight)
        NSLayoutConstraint.activate([
            statusLeft.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 16),
            statusLeft.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusRight.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -16),
            statusRight.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusRight.leadingAnchor.constraint(greaterThanOrEqualTo: statusLeft.trailingAnchor, constant: 12)
        ])

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28)
        ])

        setupLoadingOverlay()
        setupEmptyLabel()

        buildContextMenu()
        outlineView.onSpace = { [weak self] in self?.quickLookSelection() }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: AppSettings.didChange,
            object: nil
        )
        updateState()
    }

    @objc private func settingsDidChange() {
        guard let archiveURL else { return }
        open(url: archiveURL, password: password)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func configureTable() {
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "名称"
        nameColumn.width = 430
        nameColumn.minWidth = 200
        nameColumn.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "大小"
        sizeColumn.width = 90
        sizeColumn.minWidth = 64
        sizeColumn.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: false)

        let packedColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("packed"))
        packedColumn.title = "压缩后"
        packedColumn.width = 90
        packedColumn.minWidth = 64

        let dateColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("modified"))
        dateColumn.title = "修改日期"
        dateColumn.width = 145
        dateColumn.minWidth = 110
        dateColumn.sortDescriptorPrototype = NSSortDescriptor(key: "modified", ascending: false)

        let methodColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("method"))
        methodColumn.title = "方式"
        methodColumn.width = 120
        methodColumn.minWidth = 70
        methodColumn.sortDescriptorPrototype = NSSortDescriptor(key: "method", ascending: true)

        for column in [nameColumn, sizeColumn, packedColumn, dateColumn, methodColumn] {
            outlineView.addTableColumn(column)
            if column.identifier.rawValue == "size" || column.identifier.rawValue == "packed" {
                column.headerCell.alignment = .right
            }
        }
        outlineView.outlineTableColumn = nameColumn
        outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outlineView.rowHeight = 26
        outlineView.indentationPerLevel = 14
        outlineView.usesAlternatingRowBackgroundColors = false
        outlineView.gridStyleMask = []
        outlineView.intercellSpacing = NSSize(width: 4, height: 1)
        outlineView.style = .plain
        outlineView.allowsMultipleSelection = true
        outlineView.allowsEmptySelection = true
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.doubleAction = #selector(doubleClicked)
        outlineView.focusRingType = .none
        outlineView.autosaveTableColumns = false
        outlineView.sortDescriptors = [nameColumn.sortDescriptorPrototype!]
    }

    private func setupLoadingOverlay() {
        loadingOverlay.translatesAutoresizingMaskIntoConstraints = false
        loadingOverlay.wantsLayer = true
        loadingOverlay.layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.88).cgColor
        view.addSubview(loadingOverlay)
        loadingOverlay.pinEdges(to: view)

        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner.style = .spinning
        loadingSpinner.controlSize = .small
        loadingSpinner.startAnimation(nil)
        loadingLabel.translatesAutoresizingMaskIntoConstraints = false
        loadingLabel.font = .systemFont(ofSize: 13)
        loadingLabel.textColor = .secondaryLabelColor
        loadingOverlay.addSubview(loadingSpinner)
        loadingOverlay.addSubview(loadingLabel)
        NSLayoutConstraint.activate([
            loadingSpinner.centerXAnchor.constraint(equalTo: loadingOverlay.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: loadingOverlay.centerYAnchor, constant: -12),
            loadingLabel.centerXAnchor.constraint(equalTo: loadingOverlay.centerXAnchor),
            loadingLabel.topAnchor.constraint(equalTo: loadingSpinner.bottomAnchor, constant: 10)
        ])
        loadingOverlay.isHidden = true
    }

    private func setupEmptyLabel() {
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor)
        ])
        emptyLabel.isHidden = true
    }

    private func buildContextMenu() {
        contextMenu.delegate = self
        contextMenu.autoenablesItems = true
        let extract = NSMenuItem(title: "解压所选项目…", action: #selector(extractSelectedFromMenu), keyEquivalent: "")
        extract.target = self
        extract.image = UI.symbol("square.and.arrow.down", size: 14)
        contextMenu.addItem(extract)

        let quick = NSMenuItem(title: "快速预览所选文件", action: #selector(quickLookSelection), keyEquivalent: "")
        quick.target = self
        quick.image = UI.symbol("eye", size: 14)
        contextMenu.addItem(quick)

        contextMenu.addItem(.separator())
        let reveal = NSMenuItem(title: "在 Finder 中显示压缩包", action: #selector(revealArchiveTapped), keyEquivalent: "")
        reveal.target = self
        contextMenu.addItem(reveal)

        let copy = NSMenuItem(title: "复制所选路径", action: #selector(copySelectedPaths), keyEquivalent: "")
        copy.target = self
        contextMenu.addItem(copy)

        contextMenu.addItem(.separator())
        let expand = NSMenuItem(title: "全部展开", action: #selector(expandAll), keyEquivalent: "")
        expand.target = self
        contextMenu.addItem(expand)
        let collapse = NSMenuItem(title: "全部折叠", action: #selector(collapseAll), keyEquivalent: "")
        collapse.target = self
        contextMenu.addItem(collapse)
        outlineView.menu = contextMenu
    }

    // MARK: - Opening

    func open(url: URL, password: String? = nil) {
        archiveURL = url
        self.password = password
        snapshot = nil
        roots = []
        nodesByPath = [:]
        searchQuery = ""
        outlineView.reloadData()
        emptyLabel.isHidden = true
        loadingOverlay.isHidden = false
        archiveIcon.image = NSWorkspace.shared.icon(forFile: url.path)
        archiveNameLabel.stringValue = url.lastPathComponent
        archivePathLabel.stringValue = url.deletingLastPathComponent().path
        statusLeft.stringValue = "正在读取…"
        statusRight.stringValue = ""
        updateState()
        loadListing(url: url, password: password)
    }

    private func loadListing(url: URL, password: String?) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let snapshot = try ArchiveEngine.shared.list(archiveURL: url, password: password)
                DispatchQueue.main.async {
                    guard let self, self.archiveURL == url else { return }
                    self.apply(snapshot: snapshot, password: password)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.archiveURL == url else { return }
                    self.handleLoadError(error, url: url, password: password)
                }
            }
        }
    }

    private func apply(snapshot: ArchiveSnapshot, password: String?) {
        let visibleEntries = AppSettings.excludeMacMetadata
            ? snapshot.entries.filter { !MacMetadata.isMetadata($0.path) }
            : snapshot.entries
        let filtered = ArchiveSnapshot(
            url: snapshot.url,
            format: snapshot.format,
            entries: visibleEntries,
            archiveSize: snapshot.archiveSize,
            loadedAt: snapshot.loadedAt
        )
        self.snapshot = filtered
        self.password = password
        loadingOverlay.isHidden = true
        emptyLabel.isHidden = !filtered.entries.isEmpty

        roots = ArchiveNode.buildTree(from: filtered.entries)
        if let descriptor = outlineView.sortDescriptors.first {
            let key: SortKey
            switch descriptor.key {
            case "size": key = .size
            case "modified": key = .date
            case "method": key = .method
            default: key = .name
            }
            roots = ArchiveNode.sortedTree(roots, key: key, ascending: descriptor.ascending)
        }
        nodesByPath.removeAll(keepingCapacity: true)
        collectNodes(roots)
        applyFilterAndReload(expandAll: filtered.entries.count <= 100)

        archiveNameLabel.stringValue = filtered.url.lastPathComponent
        archivePathLabel.stringValue = filtered.url.deletingLastPathComponent().path
        archiveIcon.image = NSWorkspace.shared.icon(forFile: filtered.url.path)
        updateStatus()
        updateState()
        onArchiveLoaded?(filtered)
    }

    private func collectNodes(_ nodes: [ArchiveNode]) {
        for node in nodes {
            nodesByPath[node.path] = node
            collectNodes(node.children)
        }
    }

    private func handleLoadError(_ error: Error, url: URL, password: String?) {
        if let archiveError = error as? ArchiveEngineError,
           case .passwordRequired = archiveError {
            loadingOverlay.isHidden = true
            if let entered = PasswordPrompt.ask(
                title: "“\(url.lastPathComponent)”需要密码",
                message: "请输入压缩包密码。密码只会用于本次会话。"
            ) {
                self.password = entered
                loadingOverlay.isHidden = false
                loadListing(url: url, password: entered)
            } else {
                self.archiveURL = nil
                self.snapshot = nil
                statusLeft.stringValue = "已取消"
                onError?("未解压：该压缩包需要密码。")
                updateState()
            }
            return
        }

        loadingOverlay.isHidden = true
        statusLeft.stringValue = "读取失败"
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        onError?(message)
        updateState()
    }

    // MARK: - Search and sorting

    func setSearchQuery(_ query: String) {
        searchQuery = query
        applyFilterAndReload(expandAll: !query.isEmpty)
        updateStatus()
    }

    private func applyFilterAndReload(expandAll: Bool) {
        for root in roots {
            _ = root.applyFilter(searchQuery)
        }
        outlineView.reloadData()
        if expandAll {
            for root in roots where root.isVisible {
                outlineView.expandItem(root, expandChildren: true)
            }
        }
        updateState()
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = outlineView.sortDescriptors.first else { return }
        let key: SortKey
        switch descriptor.key {
        case "size": key = .size
        case "modified": key = .date
        case "method": key = .method
        default: key = .name
        }
        sortKey = key
        sortAscending = descriptor.ascending
        roots = ArchiveNode.sortedTree(roots, key: key, ascending: descriptor.ascending)
        outlineView.reloadData()
        if !searchQuery.isEmpty {
            for root in roots where root.isVisible {
                outlineView.expandItem(root, expandChildren: true)
            }
        }
    }

    // MARK: - Data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? ArchiveNode else {
            return roots.filter(\.isVisible).count
        }
        return node.visibleChildren().count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? ArchiveNode else {
            return roots.filter(\.isVisible)[index]
        }
        return node.visibleChildren()[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? ArchiveNode else { return false }
        return node.isDirectory && !node.visibleChildren().isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 26 }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? ArchiveNode, let column = tableColumn else { return nil }
        switch column.identifier.rawValue {
        case "name":
            let identifier = NSUserInterfaceItemIdentifier("ArchiveNameCell")
            let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? ArchiveNameCell ?? {
                let newCell = ArchiveNameCell()
                newCell.identifier = identifier
                return newCell
            }()
            cell.configure(name: node.name, icon: icon(for: node), encrypted: node.isEncrypted)
            return cell
        default:
            let identifier = NSUserInterfaceItemIdentifier("ArchiveTextCell")
            let cell = outlineView.makeView(withIdentifier: identifier, owner: self) as? ArchiveTextCell ?? {
                let newCell = ArchiveTextCell()
                newCell.identifier = identifier
                return newCell
            }()
            cell.valueField.alignment = (column.identifier.rawValue == "size" || column.identifier.rawValue == "packed") ? .right : .left
            switch column.identifier.rawValue {
            case "size":
                cell.valueField.stringValue = Formatting.bytes(node.displaySize)
            case "packed":
                cell.valueField.stringValue = node.isDirectory ? "—" : Formatting.bytes(node.displayPackedSize)
            case "modified":
                cell.valueField.stringValue = Formatting.date(node.modified)
            case "method":
                cell.valueField.stringValue = node.method
            default:
                cell.valueField.stringValue = ""
            }
            return cell
        }
    }

    private func icon(for node: ArchiveNode) -> NSImage? {
        if node.isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (node.name as NSString).pathExtension.lowercased()
        if let cached = iconCache[ext] { return cached }
        let image: NSImage
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            image = NSWorkspace.shared.icon(for: type)
        } else {
            image = NSWorkspace.shared.icon(for: .data)
        }
        image.size = NSSize(width: 18, height: 18)
        iconCache[ext] = image
        return image
    }

    // MARK: - Selection and actions

    var selectedNodes: [ArchiveNode] {
        outlineView.selectedRowIndexes.compactMap { outlineView.item(atRow: $0) as? ArchiveNode }
    }

    var selectedFileNode: ArchiveNode? {
        let nodes = selectedNodes
        guard nodes.count == 1, let node = nodes.first, !node.isDirectory else { return nil }
        return node
    }

    var hasArchive: Bool { snapshot != nil }
    var selectedNodeCount: Int { selectedNodes.count }
    var canQuickLook: Bool { selectedFileNode != nil }

    func extractionRequest(all: Bool) -> BrowserExtractionRequest? {
        guard let snapshot, let archiveURL else { return nil }
        if all {
            return BrowserExtractionRequest(
                archiveURL: archiveURL,
                password: password,
                entryPaths: nil,
                snapshot: snapshot,
                selectedNodeCount: snapshot.entries.count
            )
        }

        let nodes = selectedNodes
        guard !nodes.isEmpty else { return nil }
        let selectedPaths = Set(nodes.map(\.path))
        let topLevel = nodes.filter { node in
            var parent = node.parent
            while let current = parent {
                if selectedPaths.contains(current.path) { return false }
                parent = current.parent
            }
            return true
        }
        return BrowserExtractionRequest(
            archiveURL: archiveURL,
            password: password,
            entryPaths: topLevel.map(\.path),
            snapshot: snapshot,
            selectedNodeCount: topLevel.count
        )
    }

    @objc func extractSelectedFromMenu() {
        guard let request = extractionRequest(all: false) else { return }
        onExtract?(request)
    }

    @objc func quickLookSelection() {
        guard let node = selectedFileNode, let archiveURL else { return }
        guard let snapshot else { return }
        let entry = snapshot.entries.first(where: { $0.path == node.path })
        guard let entry else { return }
        prepareQuickLook(entry: entry, archiveURL: archiveURL, password: password)
    }

    private func prepareQuickLook(entry: ArchiveEntry, archiveURL: URL, password: String?) {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ArchiveX/Previews", isDirectory: true)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let workDirectory = cache.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)

        statusLeft.stringValue = "正在准备“\(entry.name)”…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                _ = try ArchiveEngine.shared.extract(
                    archiveURL: archiveURL,
                    entries: [entry.path],
                    destination: workDirectory,
                    password: password
                )
                let fileURL = workDirectory.appendingPathComponent(entry.path)
                DispatchQueue.main.async {
                    guard let self else { return }
                    if FileManager.default.fileExists(atPath: fileURL.path) {
                        PreviewWindowController.show(
                            fileURL: fileURL,
                            displayName: entry.name,
                            workDirectory: workDirectory,
                            parentWindow: self.view.window
                        )
                    } else {
                        try? FileManager.default.removeItem(at: workDirectory)
                        self.onError?("预览文件时找不到解压出来的内容。")
                    }
                    self.updateStatus()
                }
            } catch {
                DispatchQueue.main.async {
                    try? FileManager.default.removeItem(at: workDirectory)
                    if let archiveError = error as? ArchiveEngineError,
                       case .passwordRequired = archiveError {
                        if let entered = PasswordPrompt.ask(title: "预览需要密码", message: "请输入“\(archiveURL.lastPathComponent)”的密码。") {
                            self?.password = entered
                            self?.prepareQuickLook(entry: entry, archiveURL: archiveURL, password: entered)
                        }
                    } else {
                        self?.onError?((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                    }
                    self?.updateStatus()
                }
            }
        }
    }

    @objc private func doubleClicked() {
        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? ArchiveNode else { return }
        if node.isDirectory {
            if outlineView.isItemExpanded(node) {
                outlineView.collapseItem(node)
            } else {
                outlineView.expandItem(node)
            }
        } else {
            quickLookSelection()
        }
    }

    @objc func revealArchiveTapped() {
        guard let archiveURL else { return }
        onRevealArchive?(archiveURL)
    }

    @objc private func copySelectedPaths() {
        let paths = selectedNodes.map(\.path)
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    @objc func expandAll() {
        for root in roots where root.isVisible {
            outlineView.expandItem(root, expandChildren: true)
        }
    }

    @objc func collapseAll() {
        for root in roots {
            outlineView.collapseItem(root, collapseChildren: true)
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        updateState()
        updateStatus()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let hasSelection = !selectedNodes.isEmpty
        for item in menu.items {
            switch item.action {
            case #selector(extractSelectedFromMenu), #selector(copySelectedPaths):
                item.isEnabled = hasSelection
            case #selector(quickLookSelection):
                item.isEnabled = selectedFileNode != nil
            case #selector(revealArchiveTapped):
                item.isEnabled = archiveURL != nil
            default:
                break
            }
        }
    }

    // MARK: - UI state

    private func updateStatus() {
        guard let snapshot else { return }
        let visibleFiles = countVisibleFiles(roots)
        if searchQuery.isEmpty {
            statusLeft.stringValue = Formatting.itemCount(
                files: snapshot.fileCount,
                folders: snapshot.directoryCount
            )
        } else {
            statusLeft.stringValue = "找到 \(visibleFiles) 个项目"
        }
        let packed = snapshot.archiveSize > 0 ? snapshot.archiveSize : snapshot.packedPayloadSize
        statusRight.stringValue = "解压后 \(Formatting.bytes(snapshot.totalSize)) · 压缩包 \(Formatting.bytes(packed)) · 压缩率 \(Formatting.ratio(total: snapshot.totalSize, packed: packed))"
    }

    private func countVisibleFiles(_ nodes: [ArchiveNode]) -> Int {
        var count = 0
        for node in nodes where node.isVisible {
            if node.isDirectory {
                count += countVisibleFiles(node.children)
            } else {
                count += 1
            }
        }
        return count
    }

    private func updateState() {
        onStateChange?()
    }

    func focusSearch() {
        view.window?.makeFirstResponder(outlineView)
    }
}
