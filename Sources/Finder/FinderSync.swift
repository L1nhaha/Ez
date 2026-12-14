import AppKit
import Darwin
import FinderSync

@objc(ArchiveXFinderSync)
final class ArchiveXFinderSync: FIFinderSync {
    private var lastSelection: [URL] = []

    override init() {
        super.init()

        let controller = FIFinderSyncController.default()
        var directories = Set<URL>()
        let manager = FileManager.default

        // Inside the sandbox, both FileManager's home directory and
        // NSHomeDirectoryForUser point at the extension container. Resolve the
        // passwd entry instead so Finder monitors the real user folders.
        let homeURL = URL(fileURLWithPath: Self.realUserHome(), isDirectory: true)
        directories.insert(homeURL)
        for name in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures"] {
            directories.insert(homeURL.appendingPathComponent(name, isDirectory: true))
        }
        directories.insert(URL(fileURLWithPath: "/Applications", isDirectory: true))
        directories.insert(URL(fileURLWithPath: "/Users/Shared", isDirectory: true))
        directories.insert(URL(fileURLWithPath: "/Volumes", isDirectory: true))
        if let volumes = manager.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) {
            for volume in volumes where volume.path != "/" {
                directories.insert(volume)
            }
        }
        controller.directoryURLs = directories
        NSLog("ArchiveXFinderSync initialized dirs=\(directories.map(\.path).sorted())")
    }

    private static func realUserHome() -> String {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            let path = String(cString: directory)
            if !path.isEmpty { return path }
        }
        return "/Users/\(NSUserName())"
    }

    override var toolbarItemName: String { "ArchiveX" }

    override var toolbarItemToolTip: String { "ArchiveX：新建压缩包或打开应用" }

    override var toolbarItemImage: NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        let image = NSImage(systemSymbolName: "archivebox", accessibilityDescription: "ArchiveX")?
            .withSymbolConfiguration(configuration) ?? NSImage(size: NSSize(width: 16, height: 16))
        image.isTemplate = true
        return image
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let liveSelection = controller.selectedItemURLs() ?? []
        if !liveSelection.isEmpty {
            lastSelection = liveSelection
        }
        NSLog("ArchiveXFinder menu kind=\(menuKind.rawValue) live=\(liveSelection.count) cached=\(lastSelection.count)")

        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForSidebar:
            return menuForSelection(liveSelection)
        case .contextualMenuForContainer, .toolbarItemMenu:
            return menuForBackground()
        @unknown default:
            return nil
        }
    }

    // MARK: - Menus

    private func menuForSelection(_ selected: [URL]) -> NSMenu? {
        let urls = selected.isEmpty ? lastSelection : selected
        guard !urls.isEmpty else { return menuForBackground() }

        let archives = urls.filter { ArchiveFormat.isArchive($0) }
        let menu = NSMenu()
        menu.autoenablesItems = false

        if archives.count == 1, urls.count == 1 {
            menu.addItem(makeItem(
                title: "预览压缩包内容…",
                imageName: "eye",
                action: #selector(previewSelected(_:))
            ))
        }

        if !archives.isEmpty {
            let extractRoot = NSMenuItem(
                title: archives.count == 1 ? "解压到" : "分别解压到",
                action: nil,
                keyEquivalent: ""
            )
            extractRoot.image = symbol("square.and.arrow.down")
            extractRoot.isEnabled = true
            extractRoot.submenu = makeExtractMenu()
            menu.addItem(extractRoot)

            let quickRoot = NSMenuItem(title: "快速操作", action: nil, keyEquivalent: "")
            quickRoot.image = symbol("bolt")
            quickRoot.isEnabled = true
            quickRoot.submenu = makeQuickMenu(hasMultiple: archives.count > 1)
            menu.addItem(quickRoot)
        }

        if !urls.isEmpty {
            let compressRoot = NSMenuItem(title: "压缩为", action: nil, keyEquivalent: "")
            compressRoot.image = symbol("archivebox")
            compressRoot.isEnabled = true
            compressRoot.submenu = makeCompressMenu()
            menu.addItem(compressRoot)
        }

        if menu.items.isEmpty {
            menu.addItem(makeItem(
                title: "新建压缩包…",
                imageName: "plus",
                action: #selector(newArchiveAction(_:))
            ))
        }
        return menu.items.isEmpty ? nil : menu
    }

    private func menuForBackground() -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeItem(title: "新建压缩包…", imageName: "plus", action: #selector(newArchiveAction(_:))))
        menu.addItem(makeItem(title: "打开 ArchiveX", imageName: "arrow.up.forward.app", action: #selector(openArchiveX(_:))))
        return menu
    }

    private func makeExtractMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeItem(title: "桌面", imageName: "desktopcomputer", action: #selector(extractDesktop(_:))))
        menu.addItem(makeItem(title: "文稿", imageName: "doc.text", action: #selector(extractDocuments(_:))))
        menu.addItem(makeItem(title: "下载", imageName: "arrow.down.circle", action: #selector(extractDownloads(_:))))
        menu.addItem(makeItem(title: "与压缩包相同位置", imageName: "folder", action: #selector(extractSameFolder(_:))))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "选择位置…", imageName: "ellipsis.circle", action: #selector(extractChoose(_:))))
        return menu
    }

    private func makeQuickMenu(hasMultiple: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeItem(
            title: "解压到桌面，压缩包移至废纸篓",
            imageName: "trash",
            action: #selector(extractTrashDesktop(_:))
        ))
        menu.addItem(makeItem(
            title: "解压到下载，压缩包移至废纸篓",
            imageName: "trash",
            action: #selector(extractTrashDownloads(_:))
        ))
        menu.addItem(.separator())
        menu.addItem(makeItem(
            title: hasMultiple ? "测试第一个压缩包" : "测试压缩包",
            imageName: "checkmark.seal",
            action: #selector(testSelected(_:))
        ))
        return menu
    }

    private func makeCompressMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(makeItem(title: "ZIP · 保存到当前文件夹", imageName: "doc.zipper", action: #selector(compressZIPHere(_:))))
        menu.addItem(makeItem(title: "ZIP · 保存到桌面", imageName: "desktopcomputer", action: #selector(compressZIPDesktop(_:))))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "7Z · 保存到当前文件夹", imageName: "archivebox", action: #selector(compress7zHere(_:))))
        menu.addItem(makeItem(title: "7Z · 保存到桌面", imageName: "archivebox", action: #selector(compress7zDesktop(_:))))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "TAR.GZ · 保存到当前文件夹", imageName: "archivebox", action: #selector(compressTarGzHere(_:))))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "7Z 加密 · 保存到当前文件夹…", imageName: "lock", action: #selector(compressEncrypted(_:))))
        menu.addItem(makeItem(title: "选择格式与位置…", imageName: "slider.horizontal.3", action: #selector(compressCustom(_:))))
        return menu
    }

    private func makeItem(title: String, imageName: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = symbol(imageName)
        item.isEnabled = true
        return item
    }

    private func symbol(_ name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    // MARK: - Selection helpers

    /// selectedItemURLs is documented to be valid while building the menu and
    /// while running a menu action. The cache is a safety net for hosts that
    /// clear the selection before dispatching the action.
    private func currentSelection() -> [URL] {
        let live = FIFinderSyncController.default().selectedItemURLs() ?? []
        if !live.isEmpty {
            lastSelection = live
            return live
        }
        return lastSelection
    }

    private func currentArchives() -> [URL] {
        currentSelection().filter { ArchiveFormat.isArchive($0) }
    }

    private func dispatch(_ command: ArchiveCommand, failureTitle: String) {
        do {
            try CommandBridge.dispatch(command)
        } catch {
            let alert = NSAlert()
            alert.messageText = failureTitle
            alert.informativeText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            alert.alertStyle = .warning
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }

    private func noSelectionAlert() {
        let alert = NSAlert()
        alert.messageText = "没有可操作的项目"
        alert.informativeText = "请重新选择压缩包或文件后再试。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func extract(mode: DestinationMode, deleteSource: Bool) {
        let archives = currentArchives()
        guard !archives.isEmpty else {
            noSelectionAlert()
            return
        }
        var command = ArchiveCommand(action: .extract, paths: archives.map(\.path))
        command.destinationMode = mode
        command.deleteSource = deleteSource
        command.origin = "finder"
        dispatch(command, failureTitle: "无法启动解压")
    }

    // MARK: - Menu actions

    @objc private func previewSelected(_ sender: NSMenuItem) {
        guard let archive = currentArchives().first else {
            noSelectionAlert()
            return
        }
        dispatch(
            ArchiveCommand(action: .preview, paths: [archive.path]),
            failureTitle: "无法打开预览"
        )
    }

    @objc private func extractDesktop(_ sender: NSMenuItem) {
        extract(mode: .desktop, deleteSource: false)
    }

    @objc private func extractDocuments(_ sender: NSMenuItem) {
        extract(mode: .documents, deleteSource: false)
    }

    @objc private func extractDownloads(_ sender: NSMenuItem) {
        extract(mode: .downloads, deleteSource: false)
    }

    @objc private func extractSameFolder(_ sender: NSMenuItem) {
        extract(mode: .sameFolder, deleteSource: false)
    }

    @objc private func extractChoose(_ sender: NSMenuItem) {
        extract(mode: .choose, deleteSource: false)
    }

    @objc private func extractTrashDesktop(_ sender: NSMenuItem) {
        extract(mode: .desktop, deleteSource: true)
    }

    @objc private func extractTrashDownloads(_ sender: NSMenuItem) {
        extract(mode: .downloads, deleteSource: true)
    }

    @objc private func testSelected(_ sender: NSMenuItem) {
        guard let archive = currentArchives().first else {
            noSelectionAlert()
            return
        }
        dispatch(
            ArchiveCommand(action: .test, paths: [archive.path]),
            failureTitle: "无法测试压缩包"
        )
    }

    @objc private func compressZIPHere(_ sender: NSMenuItem) {
        compress(format: .zip, mode: .sameFolder)
    }

    @objc private func compressZIPDesktop(_ sender: NSMenuItem) {
        compress(format: .zip, mode: .desktop)
    }

    @objc private func compress7zHere(_ sender: NSMenuItem) {
        compress(format: .sevenZip, mode: .sameFolder)
    }

    @objc private func compress7zDesktop(_ sender: NSMenuItem) {
        compress(format: .sevenZip, mode: .desktop)
    }

    @objc private func compressTarGzHere(_ sender: NSMenuItem) {
        compress(format: .tarGzip, mode: .sameFolder)
    }

    @objc private func compressEncrypted(_ sender: NSMenuItem) {
        compress(format: .sevenZip, mode: .sameFolder, origin: "askPassword")
    }

    @objc private func compressCustom(_ sender: NSMenuItem) {
        compress(format: nil, mode: .choose)
    }

    private func compress(format: ArchiveFormat?, mode: DestinationMode, origin: String = "finder") {
        let urls = currentSelection()
        guard !urls.isEmpty else {
            noSelectionAlert()
            return
        }
        var command = ArchiveCommand(action: .compress, paths: urls.map(\.path))
        command.destinationMode = mode
        command.format = format?.rawValue
        command.origin = origin
        dispatch(command, failureTitle: "无法启动压缩")
    }

    @objc private func newArchiveAction(_ sender: NSMenuItem) {
        dispatch(
            ArchiveCommand(action: .newArchive, paths: []),
            failureTitle: "无法打开 ArchiveX"
        )
    }

    @objc private func openArchiveX(_ sender: NSMenuItem) {
        if let appURL = CommandBridge.containingAppURL() {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error {
                    NSLog("ArchiveXFinder open app failed: \(error.localizedDescription)")
                }
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: CommandBridge.bundleIdentifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
