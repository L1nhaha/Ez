import AppKit

extension NSToolbarItem.Identifier {
    static let openArchive = NSToolbarItem.Identifier("openArchive")
    static let newArchive = NSToolbarItem.Identifier("newArchive")
    static let extract = NSToolbarItem.Identifier("extract")
    static let quickLook = NSToolbarItem.Identifier("quickLook")
    static let testArchive = NSToolbarItem.Identifier("testArchive")
    static let searchArchive = NSToolbarItem.Identifier("searchArchive")
    static let settings = NSToolbarItem.Identifier("settings")
}

final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSToolbarItemValidation, NSMenuItemValidation {
    private let sidebar = SidebarViewController()
    private let content = ContentViewController()
    private let searchItem = NSSearchToolbarItem(itemIdentifier: .searchArchive)
    var onOpenArchiveRequest: ((URL) -> Void)?
    var onWindowClosed: ((MainWindowController) -> Void)?

    var representedArchiveURL: URL? { content.currentArchiveURL }
    var canReuseForNewArchive: Bool { !content.hasArchiveRequest }

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ez易压"
        window.minSize = NSSize(width: 920, height: 600)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "EzArchiveWindow"
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unified
        super.init(window: window)

        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 190
        sidebarItem.maximumThickness = 300
        sidebarItem.canCollapse = true
        split.addSplitViewItem(sidebarItem)

        let contentItem = NSSplitViewItem(viewController: content)
        contentItem.minimumThickness = 620
        split.addSplitViewItem(contentItem)
        window.contentViewController = split

        setupToolbar()
        wireCallbacks()
        window.setContentSize(NSSize(width: 1180, height: 760))
        if !window.setFrameUsingName("EzMainWindow") {
            window.center()
        }
        window.setFrameAutosaveName("EzMainWindow")
        window.delegate = self
        updateTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }


    private func setupToolbar() {
        let toolbar = NSToolbar(identifier: "EzMainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.sizeMode = .regular
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        window?.toolbar = toolbar
    }

    private func wireCallbacks() {
        sidebar.onSelectFolder = { [weak self] folder in
            self?.showLibrary(folder: folder)
        }

        content.onOpenArchivePanel = { [weak self] in self?.openArchivePanel() }
        content.onNewArchive = { [weak self] in self?.newArchivePanel() }
        content.onEnableFinder = { [weak self] in
            FinderExtensionManager.enable(presentingWindow: self?.window)
        }
        content.onRevealArchive = { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        content.onExtractRequest = { [weak self] request in
            self?.performExtraction(request: request, mode: .choose)
        }
        content.onError = { [weak self] message in
            Alert.show(title: "Ez易压", message: message, window: self?.window)
        }
        content.onArchiveLoaded = { [weak self] snapshot in
            self?.sidebar.clearSelection()
            self?.searchItem.searchField.stringValue = ""
            self?.updateTitle()
            self?.updateToolbarState()
        }
        content.onStateChange = { [weak self] in
            self?.updateTitle()
            self?.updateToolbarState()
        }
        content.onDropFiles = { [weak self] urls in
            self?.handleDroppedFiles(urls)
        }
    }

    // MARK: - Public navigation

    func windowWillClose(_ notification: Notification) {
        onWindowClosed?(self)
    }

    func showMainWindow() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openArchive(url: URL, password: String? = nil, activate: Bool = true) {
        if activate {
            showMainWindow()
        }
        searchItem.searchField.stringValue = ""
        content.openArchive(url: url, password: password)
        updateToolbarState()
    }

    func requestOpenArchive(url: URL) {
        if let onOpenArchiveRequest {
            onOpenArchiveRequest(url)
        } else {
            openArchive(url: url)
        }
    }

    func openArchivePanel() {
        let panel = NSOpenPanel()
        panel.title = "打开压缩包"
        panel.message = "选择要预览或解压的压缩包"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard ArchiveFormat.isArchive(url) else {
            Alert.show(
                title: "不支持的格式",
                message: "“\(url.lastPathComponent)”不是 Ez易压能识别的压缩包。",
                window: window
            )
            return
        }
        requestOpenArchive(url: url)
    }

    func newArchivePanel() {
        let panel = NSOpenPanel()
        panel.title = "选择要压缩的文件或文件夹"
        panel.message = "可以同时选择多个项目"
        panel.prompt = "下一步"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        CompressionOptionsWindowController.show(sources: panel.urls)
    }

    private func showLibrary(folder: URL) {
        content.showLibrary(folder: folder)
        updateTitle()
        updateToolbarState()
    }

    private func handleDroppedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let archives = urls.filter { ArchiveFormat.isArchive($0) }
        if archives.count == urls.count {
            for archive in archives {
                requestOpenArchive(url: archive)
            }
        } else {
            CompressionOptionsWindowController.show(sources: urls)
        }
    }

    // MARK: - Extraction

    private func performExtraction(request: BrowserExtractionRequest, mode: DestinationMode) {
        JobCenter.shared.extract(
            archives: [request.archiveURL],
            mode: mode,
            entries: request.entryPaths,
            password: request.password,
            parentWindow: window
        )
    }

    func extractSelected() {
        guard let request = content.selectedArchiveRequest else {
            Alert.show(title: "没有选择项目", message: "请先在压缩包中选择要解压的文件或文件夹。", window: window)
            return
        }
        performExtraction(request: request, mode: AppSettings.defaultExtractionMode)
    }

    func extractAll() {
        guard let request = content.allArchiveRequest else { return }
        performExtraction(request: request, mode: AppSettings.defaultExtractionMode)
    }

    func extractTo(_ mode: DestinationMode) {
        guard let request = content.selectedArchiveRequest ?? content.allArchiveRequest else { return }
        performExtraction(request: request, mode: mode)
    }

    @objc private func extractSelectedAction() { extractSelected() }
    @objc private func extractAllAction() { extractAll() }
    @objc private func extractDesktopAction() { extractTo(.desktop) }
    @objc private func extractDownloadsAction() { extractTo(.downloads) }
    @objc private func extractSameFolderAction() { extractTo(.sameFolder) }
    @objc private func chooseDestinationAction() { extractTo(.choose) }

    var canExtractSelected: Bool { content.hasArchive && !content.browser.selectedNodes.isEmpty }
    var canExtractAll: Bool { content.hasArchive }
    var canQuickLook: Bool { content.canQuickLook }
    var canTestArchive: Bool { content.hasArchive }

    func quickLookSelected() {
        guard content.canQuickLook else { return }
        content.quickLook()
    }

    @discardableResult
    func openNestedArchive(atPath path: String) -> Bool {
        content.openNestedArchive(atPath: path)
    }

    @discardableResult
    func selectArchiveEntry(atPath path: String) -> Bool {
        content.browser.selectNode(atPath: path)
    }

    func navigateBackInArchive() {
        content.browser.navigateBack()
    }

    func testCurrentArchive() {
        guard let snapshot = content.currentSnapshot else { return }
        JobCenter.shared.test(archive: snapshot.url, password: content.browser.password)
    }

    func refreshCurrentArchive() {
        content.reloadArchive()
    }

    func revealCurrentArchive() {
        guard let archiveURL = content.rootArchiveURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([archiveURL])
    }

    func focusSearch() {
        guard content.hasArchive else { return }
        searchItem.searchField.becomeFirstResponder()
    }

    @objc private func openToolbarTapped() { openArchivePanel() }
    @objc private func newToolbarTapped() { newArchivePanel() }
    @objc private func quickLookToolbarTapped() { quickLookSelected() }
    @objc private func testToolbarTapped() { testCurrentArchive() }
    @objc private func searchChanged() { content.setSearchQuery(searchItem.searchField.stringValue) }
    @objc private func settingsToolbarTapped() { SettingsWindowController.shared.show() }

    // MARK: - Titles and toolbar state

    func captureWindow(to url: URL) {
        guard let window, let frameView = window.contentView?.superview else { return }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
        NSLog("Ez wrote screenshot to \(url.path), size=\(rep.pixelsWide)x\(rep.pixelsHigh)")
    }

    private func updateTitle() {
        switch content.currentMode {
        case .archive:
            if let snapshot = content.currentSnapshot {
                window?.title = snapshot.url.lastPathComponent
                window?.subtitle = "\(snapshot.format.displayName) · \(Formatting.bytes(snapshot.archiveSize)) · \(snapshot.fileCount) 个文件"
                window?.representedURL = content.rootArchiveURL ?? snapshot.url
            }
        case .library:
            window?.title = content.libraryFolderURL.map(UserFolderName.displayName(for:)) ?? "Ez易压"
            window?.subtitle = content.libraryFolderURL?.path ?? ""
            window?.representedURL = content.libraryFolderURL
        case .welcome:
            window?.title = "Ez易压"
            window?.subtitle = "预览、选择、解压"
            window?.representedURL = nil
        }
    }

    private func updateToolbarState() {
        guard let toolbar = window?.toolbar else { return }
        let hasArchive = content.hasArchive
        for item in toolbar.items {
            switch item.itemIdentifier {
            case .extract, .testArchive:
                item.isEnabled = hasArchive
            case .quickLook:
                item.isEnabled = content.canQuickLook
            case .searchArchive:
                if let search = item as? NSSearchToolbarItem {
                    search.searchField.isEnabled = hasArchive
                }
            default:
                break
            }
        }
        toolbar.validateVisibleItems()
    }

    // MARK: - Toolbar delegate

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.openArchive, .newArchive, .extract, .quickLook, .testArchive, .flexibleSpace, .space, .searchArchive, .settings]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.openArchive, .newArchive, .flexibleSpace, .extract, .quickLook, .testArchive, .flexibleSpace, .searchArchive, .settings]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier {
        case .openArchive:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "打开"
            item.paletteLabel = "打开压缩包"
            item.toolTip = "打开压缩包"
            item.image = UI.symbol("folder", size: 18)
            item.target = self
            item.action = #selector(openToolbarTapped)
            item.isBordered = true
            return item

        case .newArchive:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "新建"
            item.paletteLabel = "新建压缩包"
            item.toolTip = "新建压缩包"
            item.image = UI.symbol("plus", size: 18)
            item.target = self
            item.action = #selector(newToolbarTapped)
            item.isBordered = true
            return item

        case .extract:
            let item = NSMenuToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "解压"
            item.paletteLabel = "解压"
            item.toolTip = "解压所选项目或全部内容"
            item.image = UI.symbol("square.and.arrow.down", size: 18)
            item.showsIndicator = true

            let menu = NSMenu()
            menu.autoenablesItems = true

            let selected = NSMenuItem(title: "解压所选项目…", action: #selector(extractSelectedAction), keyEquivalent: "")
            selected.target = self
            selected.image = UI.symbol("checkmark.circle", size: 14)
            menu.addItem(selected)

            let all = NSMenuItem(title: "全部解压…", action: #selector(extractAllAction), keyEquivalent: "")
            all.target = self
            all.image = UI.symbol("archivebox", size: 14)
            menu.addItem(all)
            menu.addItem(.separator())

            let desktop = NSMenuItem(title: "解压到桌面", action: #selector(extractDesktopAction), keyEquivalent: "")
            desktop.target = self
            desktop.image = UI.symbol("desktopcomputer", size: 14)
            menu.addItem(desktop)

            let downloads = NSMenuItem(title: "解压到下载", action: #selector(extractDownloadsAction), keyEquivalent: "")
            downloads.target = self
            downloads.image = UI.symbol("arrow.down.circle", size: 14)
            menu.addItem(downloads)

            let same = NSMenuItem(title: "解压到压缩包所在文件夹", action: #selector(extractSameFolderAction), keyEquivalent: "")
            same.target = self
            same.image = UI.symbol("folder", size: 14)
            menu.addItem(same)
            menu.addItem(.separator())

            let choose = NSMenuItem(title: "选择位置…", action: #selector(chooseDestinationAction), keyEquivalent: "")
            choose.target = self
            choose.image = UI.symbol("ellipsis.circle", size: 14)
            menu.addItem(choose)

            item.menu = menu
            return item

        case .quickLook:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "预览"
            item.paletteLabel = "快速预览"
            item.toolTip = "快速预览所选文件"
            item.image = UI.symbol("eye", size: 18)
            item.target = self
            item.action = #selector(quickLookToolbarTapped)
            item.isBordered = true
            return item

        case .testArchive:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "测试"
            item.paletteLabel = "测试压缩包"
            item.toolTip = "测试压缩包完整性"
            item.image = UI.symbol("checkmark.seal", size: 18)
            item.target = self
            item.action = #selector(testToolbarTapped)
            item.isBordered = true
            return item

        case .settings:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = "设置"
            item.paletteLabel = "设置"
            item.toolTip = "打开 Ez易压设置"
            item.image = UI.symbol("gearshape", size: 18)
            item.target = self
            item.action = #selector(settingsToolbarTapped)
            item.isBordered = true
            return item

        case .searchArchive:
            searchItem.label = "搜索"
            searchItem.paletteLabel = "搜索压缩包内容"
            searchItem.toolTip = "搜索压缩包内容"
            searchItem.preferredWidthForSearchField = 210
            searchItem.searchField.placeholderString = "搜索内容"
            searchItem.searchField.target = self
            searchItem.searchField.action = #selector(searchChanged)
            searchItem.searchField.sendsSearchStringImmediately = true
            searchItem.searchField.isEnabled = content.hasArchive
            return searchItem

        default:
            return nil
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        switch item.itemIdentifier {
        case .extract, .testArchive:
            return content.hasArchive
        case .quickLook:
            return content.canQuickLook
        case .openArchive, .newArchive:
            return true
        default:
            return true
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(extractSelectedAction):
            return content.hasArchive && !content.browser.selectedNodes.isEmpty
        case #selector(extractAllAction), #selector(extractDesktopAction), #selector(extractDownloadsAction),
             #selector(extractSameFolderAction), #selector(chooseDestinationAction):
            return content.hasArchive
        default:
            return true
        }
    }
}
