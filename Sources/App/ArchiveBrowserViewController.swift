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

private struct ArchiveViewState {
    let expandedPaths: Set<String>
    let selectedPaths: Set<String>
    let scrollOrigin: NSPoint
}

private struct ArchiveLevel {
    let archiveURL: URL
    var password: String?
    let displayName: String
    let pathInParent: String?
    let temporaryArchive: ArchiveTemporaryArchive?
    var snapshot: ArchiveSnapshot?
    var roots: [ArchiveNode]?
    var savedState: ArchiveViewState?
}

private final class ArchiveDragContext {
    let archiveURL: URL
    private let lock = NSLock()
    private var storedPassword: String?

    init(archiveURL: URL, password: String?) {
        self.archiveURL = archiveURL
        storedPassword = password
    }

    var password: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedPassword
    }

    func updatePassword(_ password: String) {
        lock.lock()
        storedPassword = password
        lock.unlock()
    }
}

private final class ArchivePromisePayload {
    let context: ArchiveDragContext
    let item: ArchiveExportItem
    let temporaryArchive: ArchiveTemporaryArchive?
    private let lock = NSLock()
    private var released = false

    init(context: ArchiveDragContext, item: ArchiveExportItem, temporaryArchive: ArchiveTemporaryArchive?) {
        self.context = context
        self.item = item
        self.temporaryArchive = temporaryArchive
        temporaryArchive?.retain()
    }

    deinit {
        release()
    }

    func release() {
        lock.lock()
        guard !released else {
            lock.unlock()
            return
        }
        released = true
        lock.unlock()
        temporaryArchive?.release()
    }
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

final class ArchiveBrowserViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate, NSFilePromiseProviderDelegate, NSMenuItemValidation {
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
    private let backButton = NSButton(title: "返回", target: nil, action: nil)
    private var rootIconLeadingConstraint: NSLayoutConstraint?
    private var nestedIconLeadingConstraint: NSLayoutConstraint?
    private var levels: [ArchiveLevel] = []
    private var loadGeneration = 0
    private var isTransitioning = false
    private var copyInFlight = 0
    private var activeDragContext: ArchiveDragContext?
    private let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Ez.FilePromiseCallbacks"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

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

        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.bezelStyle = .inline
        backButton.image = UI.symbol("chevron.left", size: 11, weight: .medium)
        backButton.imagePosition = .imageLeading
        backButton.font = .systemFont(ofSize: 11.5)
        backButton.target = self
        backButton.action = #selector(navigateBack)
        backButton.isHidden = true

        revealButton.translatesAutoresizingMaskIntoConstraints = false
        revealButton.bezelStyle = .inline
        revealButton.title = "在 Finder 中显示"
        revealButton.image = UI.symbol("arrow.up.forward.app", size: 12)
        revealButton.imagePosition = .imageLeading
        revealButton.font = .systemFont(ofSize: 11.5)
        revealButton.target = self
        revealButton.action = #selector(revealArchiveTapped)

        header.addSubview(backButton)
        header.addSubview(archiveIcon)
        header.addSubview(archiveNameLabel)
        header.addSubview(archivePathLabel)
        header.addSubview(revealButton)

        rootIconLeadingConstraint = archiveIcon.leadingAnchor.constraint(equalTo: header.leadingAnchor)
        nestedIconLeadingConstraint = archiveIcon.leadingAnchor.constraint(
            equalTo: backButton.trailingAnchor,
            constant: 8
        )
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 48),
            backButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            backButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            rootIconLeadingConstraint!,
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
        reloadArchive()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        for level in levels {
            level.temporaryArchive?.releaseFromUI()
        }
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
        outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
        outlineView.setDraggingSourceOperationMask([], forLocal: true)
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

        let openNested = NSMenuItem(title: "打开压缩包", action: #selector(openNestedArchiveFromMenu), keyEquivalent: "")
        openNested.target = self
        openNested.image = UI.symbol("archivebox", size: 14)
        contextMenu.addItem(openNested)

        let extract = NSMenuItem(title: "解压所选项目…", action: #selector(extractSelectedFromMenu), keyEquivalent: "")
        extract.target = self
        extract.image = UI.symbol("square.and.arrow.down", size: 14)
        contextMenu.addItem(extract)

        let quick = NSMenuItem(title: "快速预览所选文件", action: #selector(quickLookSelection), keyEquivalent: "")
        quick.target = self
        quick.image = UI.symbol("eye", size: 14)
        contextMenu.addItem(quick)

        let copyFiles = NSMenuItem(title: "复制文件", action: #selector(copy(_:)), keyEquivalent: "c")
        copyFiles.target = self
        copyFiles.image = UI.symbol("doc.on.doc", size: 14)
        contextMenu.addItem(copyFiles)

        contextMenu.addItem(.separator())
        let reveal = NSMenuItem(title: "在 Finder 中显示压缩包", action: #selector(revealArchiveTapped), keyEquivalent: "")
        reveal.target = self
        contextMenu.addItem(reveal)

        let copyPath = NSMenuItem(title: "复制压缩包内路径", action: #selector(copySelectedPaths), keyEquivalent: "")
        copyPath.target = self
        contextMenu.addItem(copyPath)

        contextMenu.addItem(.separator())
        let expand = NSMenuItem(title: "全部展开", action: #selector(expandAll), keyEquivalent: "")
        expand.target = self
        contextMenu.addItem(expand)
        let collapse = NSMenuItem(title: "全部折叠", action: #selector(collapseAll), keyEquivalent: "")
        collapse.target = self
        contextMenu.addItem(collapse)
        outlineView.menu = contextMenu
    }

    // MARK: - Opening and navigation

    var rootArchiveURL: URL? {
        levels.first?.archiveURL ?? archiveURL
    }

    func open(url: URL, password: String? = nil) {
        loadGeneration += 1
        releaseCurrentLevels()
        isTransitioning = false
        levels = [ArchiveLevel(
            archiveURL: url,
            password: password,
            displayName: url.lastPathComponent,
            pathInParent: nil,
            temporaryArchive: nil
        )]
        archiveURL = url
        self.password = password
        snapshot = nil
        roots = []
        nodesByPath = [:]
        searchQuery = ""
        outlineView.reloadData()
        emptyLabel.isHidden = true
        loadingOverlay.isHidden = false
        loadingLabel.stringValue = "正在读取压缩包…"
        statusLeft.stringValue = "正在读取…"
        statusRight.stringValue = ""
        updateHeader()
        updateState()
        loadCurrentLevel(rootOpen: true)
    }

    private func releaseCurrentLevels() {
        for level in levels {
            level.temporaryArchive?.releaseFromUI()
        }
        levels.removeAll()
    }

    func reloadArchive() {
        guard let index = levels.indices.last else { return }
        let state = captureViewState()
        searchQuery = ""
        levels[index].password = password
        levels[index].snapshot = snapshot
        levels[index].roots = roots
        levels[index].savedState = state
        loadGeneration += 1
        loadingOverlay.isHidden = false
        loadingLabel.stringValue = "正在重新读取压缩包…"
        loadCurrentLevel(restoring: state, rootOpen: false)
    }

    private func loadCurrentLevel(restoring state: ArchiveViewState? = nil, rootOpen: Bool = false) {
        guard let index = levels.indices.last else { return }
        let level = levels[index]
        let generation = loadGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let loaded = try ArchiveEngine.shared.list(
                    archiveURL: level.archiveURL,
                    password: level.password
                )
                DispatchQueue.main.async {
                    guard let self, self.loadGeneration == generation,
                          self.levels.indices.contains(index),
                          self.levels[index].archiveURL == level.archiveURL else { return }
                    self.apply(snapshot: loaded, password: level.password, restoring: state)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.loadGeneration == generation,
                          self.levels.indices.contains(index),
                          self.levels[index].archiveURL == level.archiveURL else { return }
                    if let archiveError = error as? ArchiveEngineError,
                       case .passwordRequired = archiveError {
                        if let entered = PasswordPrompt.ask(
                            title: "“\(level.displayName)”需要密码",
                            message: "请输入压缩包密码。密码只会用于本次会话。"
                        ), !entered.isEmpty {
                            self.levels[index].password = entered
                            if index == self.levels.count - 1 {
                                self.password = entered
                            }
                            self.loadCurrentLevel(restoring: state, rootOpen: rootOpen)
                        } else {
                            self.handleLoadCancellation(rootOpen: rootOpen)
                        }
                    } else {
                        self.handleLoadError(error, rootOpen: rootOpen)
                    }
                }
            }
        }
    }

    private func handleLoadCancellation(rootOpen: Bool) {
        loadingOverlay.isHidden = true
        if rootOpen {
            releaseCurrentLevels()
            archiveURL = nil
            snapshot = nil
            roots = []
            nodesByPath = [:]
            outlineView.reloadData()
            emptyLabel.isHidden = true
            statusLeft.stringValue = "已取消"
            statusRight.stringValue = ""
            updateHeader()
            onError?("未解压：该压缩包需要密码。")
            updateState()
        } else {
            updateHeader()
            updateStatus()
            statusLeft.stringValue = "已取消"
            updateState()
        }
    }

    private func handleLoadError(_ error: Error, rootOpen: Bool) {
        loadingOverlay.isHidden = true
        statusLeft.stringValue = "读取失败"
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        onError?(message)
        if rootOpen {
            emptyLabel.isHidden = true
        }
        updateHeader()
        updateState()
    }

    private func apply(snapshot: ArchiveSnapshot, password: String?, restoring state: ArchiveViewState?) {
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
        self.archiveURL = filtered.url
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
            sortKey = key
            sortAscending = descriptor.ascending
            roots = ArchiveNode.sortedTree(roots, key: key, ascending: descriptor.ascending)
        }
        nodesByPath.removeAll(keepingCapacity: true)
        collectNodes(roots)
        applyFilterAndReload(expandAll: !searchQuery.isEmpty || filtered.entries.count <= 100)

        if let index = levels.indices.last {
            levels[index].password = password
            levels[index].snapshot = filtered
            levels[index].roots = roots
        }

        updateHeader()
        if let state {
            restoreViewState(state)
        } else {
            outlineView.deselectAll(nil)
            if outlineView.numberOfRows > 0 {
                outlineView.scrollRowToVisible(0)
            }
        }
        updateStatus()
        updateState()
        onArchiveLoaded?(filtered)
    }

    private func updateHeader() {
        guard let level = levels.last else {
            backButton.isHidden = true
            nestedIconLeadingConstraint?.isActive = false
            rootIconLeadingConstraint?.isActive = true
            archiveNameLabel.stringValue = ""
            archivePathLabel.stringValue = ""
            archiveIcon.image = nil
            revealButton.title = "在 Finder 中显示"
            return
        }

        archiveIcon.image = NSWorkspace.shared.icon(forFile: level.archiveURL.path)
        archiveNameLabel.stringValue = level.displayName
        if levels.count > 1 {
            backButton.isHidden = false
            rootIconLeadingConstraint?.isActive = false
            nestedIconLeadingConstraint?.isActive = true
            archivePathLabel.stringValue = breadcrumbText()
            revealButton.title = "在 Finder 中显示外层压缩包"
        } else {
            backButton.isHidden = true
            nestedIconLeadingConstraint?.isActive = false
            rootIconLeadingConstraint?.isActive = true
            archivePathLabel.stringValue = level.archiveURL.deletingLastPathComponent().path
            revealButton.title = "在 Finder 中显示"
        }
    }

    private func breadcrumbText() -> String {
        guard let first = levels.first else { return "" }
        var parts = [first.displayName]
        for level in levels.dropFirst() {
            let path = level.pathInParent ?? level.displayName
            parts.append(contentsOf: path.split(separator: "/").map(String.init))
        }
        return parts.joined(separator: " › ")
    }

    private func collectNodes(_ nodes: [ArchiveNode]) {
        for node in nodes {
            nodesByPath[node.path] = node
            collectNodes(node.children)
        }
    }

    private func saveCurrentLevel() {
        guard let index = levels.indices.last else { return }
        levels[index].password = password
        levels[index].snapshot = snapshot
        levels[index].roots = roots
        levels[index].savedState = captureViewState()
    }

    private func captureViewState() -> ArchiveViewState {
        var expanded = Set<String>()
        for row in 0..<outlineView.numberOfRows {
            guard let node = outlineView.item(atRow: row) as? ArchiveNode,
                  node.isDirectory,
                  outlineView.isItemExpanded(node) else { continue }
            expanded.insert(node.path)
        }
        return ArchiveViewState(
            expandedPaths: expanded,
            selectedPaths: Set(selectedNodes.map(\.path)),
            scrollOrigin: scrollView.contentView.bounds.origin
        )
    }

    private func restoreViewState(_ state: ArchiveViewState) {
        for root in roots {
            outlineView.collapseItem(root, collapseChildren: true)
        }
        for path in state.expandedPaths.sorted(by: { pathDepth($0) < pathDepth($1) }) {
            if let node = nodesByPath[path], node.isDirectory {
                outlineView.expandItem(node)
            }
        }

        var indexes = IndexSet()
        for path in state.selectedPaths {
            guard let node = nodesByPath[path] else { continue }
            let row = outlineView.row(forItem: node)
            if row >= 0 {
                indexes.insert(row)
            }
        }
        outlineView.selectRowIndexes(indexes, byExtendingSelection: false)
        if let first = indexes.first {
            outlineView.scrollRowToVisible(first)
        } else {
            scrollView.contentView.scroll(to: state.scrollOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private func pathDepth(_ path: String) -> Int {
        path.split(separator: "/").count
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

    private func topLevelSelectedNodes() -> [ArchiveNode] {
        let nodes = selectedNodes
        let selectedPaths = Set(nodes.map(\.path))
        return nodes.filter { node in
            var parent = node.parent
            while let current = parent {
                if selectedPaths.contains(current.path) { return false }
                parent = current.parent
            }
            return true
        }
    }

    private func isNestedArchive(_ node: ArchiveNode) -> Bool {
        !node.isDirectory && ArchiveFormat.detect(URL(fileURLWithPath: node.name)) != nil
    }

    private var selectedNestedArchiveNode: ArchiveNode? {
        let nodes = selectedNodes
        guard nodes.count == 1, let node = nodes.first, isNestedArchive(node) else { return nil }
        return node
    }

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

        let topLevel = topLevelSelectedNodes()
        guard !topLevel.isEmpty else { return nil }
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

    // MARK: - Nested archives

    @objc private func openNestedArchiveFromMenu() {
        guard let node = selectedNestedArchiveNode else { return }
        enterNestedArchive(node)
    }

    @discardableResult
    func openNestedArchive(atPath path: String) -> Bool {
        guard let node = nodesByPath[path], isNestedArchive(node) else { return false }
        enterNestedArchive(node)
        return true
    }

    @discardableResult
    func selectNode(atPath path: String) -> Bool {
        guard let node = nodesByPath[path] else { return false }
        let row = outlineView.row(forItem: node)
        guard row >= 0 else { return false }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
        return true
    }

    private func enterNestedArchive(_ node: ArchiveNode) {
        guard !isTransitioning,
              let snapshot,
              let sourceURL = archiveURL,
              let entry = snapshot.entries.first(where: { $0.path == node.path }) else { return }

        saveCurrentLevel()
        let sourceIndex = levels.count - 1
        let generation = loadGeneration
        let sourcePassword = password
        isTransitioning = true
        loadingOverlay.isHidden = false
        loadingLabel.stringValue = "正在打开“\(node.name)”…"
        statusLeft.stringValue = "正在打开“\(node.name)”…"

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ez-Nested-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            finishNestedFailure(error, directory: nil)
            return
        }
        let sourceTemporary = levels.last?.temporaryArchive
        sourceTemporary?.retain()

        ArchiveFileExport.extractWithPassword(
            archiveURL: sourceURL,
            entries: [entry.path],
            destination: directory,
            password: { sourcePassword },
            prompt: { [weak self] in
                guard let self else { return nil }
                let entered = PasswordPrompt.ask(
                    title: "打开“\(node.name)”需要密码",
                    message: "请输入“\(sourceURL.lastPathComponent)”的密码。密码只会用于本次会话。"
                )
                if let entered, !entered.isEmpty,
                   self.levels.indices.contains(sourceIndex),
                   self.levels[sourceIndex].archiveURL == sourceURL {
                    self.levels[sourceIndex].password = entered
                    if sourceIndex == self.levels.count - 1 {
                        self.password = entered
                    }
                }
                return entered
            },
            completion: { [weak self] result in
                sourceTemporary?.release()
                guard let self else {
                    try? FileManager.default.removeItem(at: directory)
                    return
                }
                guard self.loadGeneration == generation,
                      self.levels.indices.contains(sourceIndex),
                      self.levels[sourceIndex].archiveURL == sourceURL else {
                    try? FileManager.default.removeItem(at: directory)
                    return
                }
                switch result {
                case .success(let usedPassword):
                    let nestedURL = directory.appendingPathComponent(entry.path)
                    guard FileManager.default.fileExists(atPath: nestedURL.path) else {
                        self.finishNestedFailure(
                            ArchiveEngineError.failed("找不到解压出来的内层压缩包。"),
                            directory: directory
                        )
                        return
                    }
                    self.listNestedArchive(
                        nestedURL: nestedURL,
                        directory: directory,
                        entry: entry,
                        inheritedPassword: usedPassword,
                        sourceIndex: sourceIndex,
                        generation: generation
                    )
                case .failure(let error):
                    self.finishNestedFailure(error, directory: directory)
                }
            }
        )
    }

    private func listNestedArchive(
        nestedURL: URL,
        directory: URL,
        entry: ArchiveEntry,
        inheritedPassword: String?,
        sourceIndex: Int,
        generation: Int
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let loaded = try ArchiveEngine.shared.list(
                    archiveURL: nestedURL,
                    password: inheritedPassword
                )
                DispatchQueue.main.async {
                    guard let self, self.loadGeneration == generation,
                          self.levels.indices.contains(sourceIndex),
                          sourceIndex == self.levels.count - 1 else {
                        try? FileManager.default.removeItem(at: directory)
                        return
                    }
                    self.finishNestedOpen(
                        snapshot: loaded,
                        password: inheritedPassword,
                        directory: directory,
                        nestedURL: nestedURL,
                        entry: entry
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.loadGeneration == generation,
                          self.levels.indices.contains(sourceIndex),
                          sourceIndex == self.levels.count - 1 else {
                        try? FileManager.default.removeItem(at: directory)
                        return
                    }
                    if let archiveError = error as? ArchiveEngineError,
                       case .passwordRequired = archiveError {
                        if let entered = PasswordPrompt.ask(
                            title: "“\(entry.name)”需要密码",
                            message: "请输入内层压缩包的密码。密码只会用于本次会话。"
                        ), !entered.isEmpty {
                            self.listNestedArchive(
                                nestedURL: nestedURL,
                                directory: directory,
                                entry: entry,
                                inheritedPassword: entered,
                                sourceIndex: sourceIndex,
                                generation: generation
                            )
                        } else {
                            self.finishNestedFailure(ArchiveEngineError.cancelled, directory: directory)
                        }
                    } else {
                        self.finishNestedFailure(error, directory: directory)
                    }
                }
            }
        }
    }

    private func finishNestedOpen(
        snapshot: ArchiveSnapshot,
        password: String?,
        directory: URL,
        nestedURL: URL,
        entry: ArchiveEntry
    ) {
        isTransitioning = false
        let temporary = ArchiveTemporaryArchive(directory: directory, fileURL: nestedURL)
        levels.append(ArchiveLevel(
            archiveURL: nestedURL,
            password: password,
            displayName: entry.name,
            pathInParent: entry.path,
            temporaryArchive: temporary
        ))
        archiveURL = nestedURL
        self.password = password
        searchQuery = ""
        apply(snapshot: snapshot, password: password, restoring: nil)
    }

    private func finishNestedFailure(_ error: Error, directory: URL?) {
        isTransitioning = false
        loadingOverlay.isHidden = true
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        if let archiveError = error as? ArchiveEngineError,
           case .cancelled = archiveError {
            updateHeader()
            updateStatus()
            statusLeft.stringValue = "已取消"
            updateState()
            return
        }
        onError?((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        updateHeader()
        updateStatus()
        updateState()
    }

    @objc func navigateBack() {
        guard levels.count > 1, !isTransitioning else { return }
        loadGeneration += 1
        let popped = levels.removeLast()
        popped.temporaryArchive?.releaseFromUI()
        guard let parent = levels.last else { return }

        let state = parent.savedState
        archiveURL = parent.archiveURL
        password = parent.password
        snapshot = parent.snapshot
        roots = parent.roots ?? []
        searchQuery = ""
        for root in roots {
            _ = root.applyFilter("")
        }
        roots = ArchiveNode.sortedTree(roots, key: sortKey, ascending: sortAscending)
        nodesByPath.removeAll(keepingCapacity: true)
        collectNodes(roots)
        levels[levels.count - 1].roots = roots
        levels[levels.count - 1].savedState = nil

        outlineView.reloadData()
        loadingOverlay.isHidden = true
        updateHeader()
        if let state {
            restoreViewState(state)
        }
        updateStatus()
        updateState()
        if let snapshot {
            onArchiveLoaded?(snapshot)
        }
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
            .appendingPathComponent("Ez/Previews", isDirectory: true)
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
        } else if isNestedArchive(node) {
            enterNestedArchive(node)
        } else {
            quickLookSelection()
        }
    }

    @objc func revealArchiveTapped() {
        guard let rootArchiveURL else { return }
        onRevealArchive?(rootArchiveURL)
    }

    // MARK: - Copy and drag

    @objc func copy(_ sender: Any?) {
        copySelectedFiles()
    }

    private func copySelectedFiles() {
        guard copyInFlight == 0,
              !isTransitioning,
              let sourceURL = archiveURL else { return }
        let nodes = topLevelSelectedNodes()
        guard !nodes.isEmpty else { return }

        let items = nodes.map {
            ArchiveExportItem(path: $0.path, name: $0.name, isDirectory: $0.isDirectory)
        }
        let sourceIndex = levels.count - 1
        let generation = loadGeneration
        let sourcePassword = password
        let sourceTemporary = levels.last?.temporaryArchive
        sourceTemporary?.retain()
        let staging: URL
        do {
            staging = try ClipboardStaging.shared.makeDirectory()
        } catch {
            sourceTemporary?.release()
            onError?("无法创建复制用的临时目录：\(error.localizedDescription)")
            return
        }

        copyInFlight += 1
        statusLeft.stringValue = "正在准备复制…"
        ArchiveFileExport.extractWithPassword(
            archiveURL: sourceURL,
            entries: items.map(\.path),
            destination: staging,
            password: { sourcePassword },
            prompt: { [weak self] in
                guard let self else { return nil }
                let entered = PasswordPrompt.ask(
                    title: "复制需要密码",
                    message: "请输入“\(sourceURL.lastPathComponent)”的密码。密码只会用于本次会话。"
                )
                if let entered, !entered.isEmpty,
                   self.levels.indices.contains(sourceIndex),
                   self.levels[sourceIndex].archiveURL == sourceURL {
                    self.levels[sourceIndex].password = entered
                    if sourceIndex == self.levels.count - 1 {
                        self.password = entered
                    }
                }
                return entered
            },
            progress: { [weak self] value in
                guard let value else { return }
                DispatchQueue.main.async {
                    guard let self, self.loadGeneration == generation else { return }
                    self.statusLeft.stringValue = "正在准备复制… \(Int(value * 100))%"
                }
            },
            completion: { [weak self] result in
                sourceTemporary?.release()
                guard let self else {
                    ClipboardStaging.shared.discard(staging)
                    return
                }
                self.copyInFlight = max(0, self.copyInFlight - 1)
                switch result {
                case .failure(let error):
                    ClipboardStaging.shared.discard(staging)
                    if self.loadGeneration == generation {
                        if let archiveError = error as? ArchiveEngineError,
                           case .cancelled = archiveError {
                            self.statusLeft.stringValue = "已取消复制"
                        } else {
                            self.onError?((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                            self.updateStatus()
                        }
                    }
                case .success:
                    let urls = items.map { staging.appendingPathComponent($0.path) }
                    guard urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
                        ClipboardStaging.shared.discard(staging)
                        if self.loadGeneration == generation {
                            self.onError?("复制文件时找不到解压出来的内容。")
                            self.updateStatus()
                        }
                        return
                    }
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else {
                        ClipboardStaging.shared.discard(staging)
                        if self.loadGeneration == generation {
                            self.onError?("无法把文件放到剪贴板。")
                            self.updateStatus()
                        }
                        return
                    }
                    ClipboardStaging.shared.adopt(staging)
                    if self.loadGeneration == generation {
                        self.statusLeft.stringValue = "已复制 \(items.count) 个项目，可在 Finder 中粘贴"
                    }
                }
            }
        )
    }

    private func hasSelectedAncestor(_ node: ArchiveNode) -> Bool {
        let paths = Set(selectedNodes.map(\.path))
        var parent = node.parent
        while let current = parent {
            if paths.contains(current.path) { return true }
            parent = current.parent
        }
        return false
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard !isTransitioning,
              let node = item as? ArchiveNode,
              let sourceURL = archiveURL,
              !hasSelectedAncestor(node) else { return nil }

        let context: ArchiveDragContext
        if let existing = activeDragContext, existing.archiveURL == sourceURL {
            context = existing
        } else {
            context = ArchiveDragContext(archiveURL: sourceURL, password: password)
            activeDragContext = context
        }

        let exportItem = ArchiveExportItem(
            path: node.path,
            name: node.name,
            isDirectory: node.isDirectory
        )
        let payload = ArchivePromisePayload(
            context: context,
            item: exportItem,
            temporaryArchive: levels.last?.temporaryArchive
        )
        let type: UTType
        if node.isDirectory {
            type = .folder
        } else if let detected = UTType(filenameExtension: (node.name as NSString).pathExtension) {
            type = detected
        } else {
            type = .data
        }
        let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: self)
        provider.userInfo = payload
        return provider
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        validateDrop info: NSDraggingInfo,
        proposedItem item: Any?,
        proposedChildIndex index: Int
    ) -> NSDragOperation {
        []
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        acceptDrop info: NSDraggingInfo,
        item: Any?,
        childIndex index: Int
    ) -> Bool {
        false
    }

    func outlineView(
        _ outlineView: NSOutlineView,
        draggingSession session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        activeDragContext = nil
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (filePromiseProvider.userInfo as? ArchivePromisePayload)?.item.name ?? "未命名"
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        promiseQueue
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        guard let payload = filePromiseProvider.userInfo as? ArchivePromisePayload else {
            completionHandler(ArchiveEngineError.failed("无法读取拖拽项目。"))
            return
        }
        ArchiveFileExport.writePromiseItem(
            archiveURL: payload.context.archiveURL,
            item: payload.item,
            password: { payload.context.password },
            prompt: {
                let entered = PasswordPrompt.ask(
                    title: "复制“\(payload.item.name)”需要密码",
                    message: "请输入压缩包密码。密码只会用于本次会话。"
                )
                if let entered, !entered.isEmpty {
                    payload.context.updatePassword(entered)
                }
                return entered
            },
            destination: url,
            completion: { error in
                payload.release()
                completionHandler(error)
            }
        )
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
        let canCopy = hasSelection && copyInFlight == 0 && !isTransitioning
        let canOpenNested = selectedNestedArchiveNode != nil && !isTransitioning
        for item in menu.items {
            switch item.action {
            case #selector(openNestedArchiveFromMenu):
                item.isHidden = !canOpenNested
                item.isEnabled = canOpenNested
            case #selector(extractSelectedFromMenu), #selector(copy(_:)):
                item.isEnabled = canCopy
            case #selector(copySelectedPaths):
                item.isEnabled = hasSelection && !isTransitioning
            case #selector(quickLookSelection):
                item.isEnabled = selectedFileNode != nil && !isTransitioning
            case #selector(revealArchiveTapped):
                item.isEnabled = rootArchiveURL != nil
            default:
                break
            }
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copy(_:)) {
            return copyInFlight == 0 && !isTransitioning && !topLevelSelectedNodes().isEmpty
        }
        return true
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
