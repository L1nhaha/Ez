import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var mainWindowControllers: [MainWindowController] = []
    private var pendingWindowWorkItem: DispatchWorkItem?
    private var handledExternalCommand = false
    private var screenshotOutput: URL?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = true
        NotificationManager.shared.configure()
        buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ClipboardStaging.shared.prepare()

        if let commandIndex = CommandLine.arguments.firstIndex(of: "--handle-command-file"),
           commandIndex + 1 < CommandLine.arguments.count {
            handledExternalCommand = true
            handleCommandFile(path: CommandLine.arguments[commandIndex + 1])
            return
        }

        if let commandIndex = CommandLine.arguments.firstIndex(of: "--handle-command-url"),
           commandIndex + 1 < CommandLine.arguments.count,
           let url = URL(string: CommandLine.arguments[commandIndex + 1]) {
            handledExternalCommand = true
            handleBridgeCommand(url: url)
            return
        }

        if let compressionIndex = CommandLine.arguments.firstIndex(of: "--screenshot-compression"),
           compressionIndex + 1 < CommandLine.arguments.count {
            let output = URL(fileURLWithPath: CommandLine.arguments[compressionIndex + 1])
            handledExternalCommand = true
            let source = URL(fileURLWithPath: CommandLine.arguments.count > compressionIndex + 2
                ? CommandLine.arguments[compressionIndex + 2]
                : "Samples/设计资料.zip")
            let controller = CompressionOptionsWindowController.show(sources: [source], format: .zip)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                controller?.capture(to: output)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        if let settingsIndex = CommandLine.arguments.firstIndex(of: "--screenshot-settings"),
           settingsIndex + 1 < CommandLine.arguments.count {
            var tabIndex = 0
            var outputPath = CommandLine.arguments[settingsIndex + 1]
            if settingsIndex + 2 < CommandLine.arguments.count, let requested = Int(outputPath) {
                tabIndex = requested
                outputPath = CommandLine.arguments[settingsIndex + 2]
            }
            let output = URL(fileURLWithPath: outputPath)
            handledExternalCommand = true
            SettingsWindowController.shared.show()
            SettingsWindowController.shared.selectTab(index: tabIndex)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                SettingsWindowController.shared.capture(to: output)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        if let welcomeIndex = CommandLine.arguments.firstIndex(of: "--screenshot-welcome"),
           welcomeIndex + 1 < CommandLine.arguments.count {
            screenshotOutput = URL(fileURLWithPath: CommandLine.arguments[welcomeIndex + 1])
            handledExternalCommand = true
            let controller = showMainWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, let output = self.screenshotOutput else { return }
                controller.captureWindow(to: output)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        if let nestedIndex = CommandLine.arguments.firstIndex(of: "--screenshot-nested"),
           nestedIndex + 3 < CommandLine.arguments.count {
            let archive = URL(fileURLWithPath: CommandLine.arguments[nestedIndex + 1])
            let entryPath = CommandLine.arguments[nestedIndex + 2]
            screenshotOutput = URL(fileURLWithPath: CommandLine.arguments[nestedIndex + 3])
            handledExternalCommand = true
            let controller = showMainWindow()
            controller.openArchive(url: archive)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                _ = controller.openNestedArchive(atPath: entryPath)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    guard let self, let output = self.screenshotOutput else { return }
                    controller.captureWindow(to: output)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        NSApp.terminate(nil)
                    }
                }
            }
            return
        }

        if let backIndex = CommandLine.arguments.firstIndex(of: "--screenshot-nested-back"),
           backIndex + 4 < CommandLine.arguments.count {
            let archive = URL(fileURLWithPath: CommandLine.arguments[backIndex + 1])
            let entryPath = CommandLine.arguments[backIndex + 2]
            let selectedPath = CommandLine.arguments[backIndex + 3]
            screenshotOutput = URL(fileURLWithPath: CommandLine.arguments[backIndex + 4])
            handledExternalCommand = true
            let controller = showMainWindow()
            controller.openArchive(url: archive)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                _ = controller.selectArchiveEntry(atPath: selectedPath)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    _ = controller.openNestedArchive(atPath: entryPath)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        controller.navigateBackInArchive()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                            guard let self, let output = self.screenshotOutput else { return }
                            controller.captureWindow(to: output)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                NSApp.terminate(nil)
                            }
                        }
                    }
                }
            }
            return
        }

        if let tabsIndex = CommandLine.arguments.firstIndex(of: "--screenshot-tabs"),
           tabsIndex + 3 < CommandLine.arguments.count {
            let firstArchive = URL(fileURLWithPath: CommandLine.arguments[tabsIndex + 1])
            let secondArchive = URL(fileURLWithPath: CommandLine.arguments[tabsIndex + 2])
            let output = URL(fileURLWithPath: CommandLine.arguments[tabsIndex + 3])
            handledExternalCommand = true
            _ = openArchive(url: firstArchive, modeOverride: .tab)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                let controller = self.openArchive(url: secondArchive, modeOverride: .tab)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    controller.captureWindow(to: output)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        NSApp.terminate(nil)
                    }
                }
            }
            return
        }

        if let windowsIndex = CommandLine.arguments.firstIndex(of: "--screenshot-windows"),
           windowsIndex + 3 < CommandLine.arguments.count {
            let firstArchive = URL(fileURLWithPath: CommandLine.arguments[windowsIndex + 1])
            let secondArchive = URL(fileURLWithPath: CommandLine.arguments[windowsIndex + 2])
            let output = URL(fileURLWithPath: CommandLine.arguments[windowsIndex + 3])
            handledExternalCommand = true
            _ = openArchive(url: firstArchive, modeOverride: .window)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                let controller = self.openArchive(url: secondArchive, modeOverride: .window)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    controller.captureWindow(to: output)
                    NSLog("Ez window diagnostic: controllers=\(self.mainWindowControllers.count) tabs=\(controller.window?.tabbedWindows?.count ?? 0)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        NSApp.terminate(nil)
                    }
                }
            }
            return
        }

        if let diagnosticIndex = CommandLine.arguments.firstIndex(of: "--window-diagnostic"),
           diagnosticIndex + 2 < CommandLine.arguments.count {
            let firstArchive = URL(fileURLWithPath: CommandLine.arguments[diagnosticIndex + 1])
            let secondArchive = URL(fileURLWithPath: CommandLine.arguments[diagnosticIndex + 2])
            handledExternalCommand = true
            let first = openArchive(url: firstArchive, modeOverride: .tab)
            let same = openArchive(url: firstArchive, modeOverride: .tab)
            let second = openArchive(url: secondArchive, modeOverride: .tab)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                let tabCount = first.window?.tabbedWindows?.count ?? 0
                print("controllers=\(self.mainWindowControllers.count) samePathReused=\(first === same) secondIsTab=\(first !== second) tabs=\(tabCount)")
                exit(0)
            }
            return
        }

        if let screenshotIndex = CommandLine.arguments.firstIndex(of: "--screenshot"),
           screenshotIndex + 2 < CommandLine.arguments.count {
            let archive = URL(fileURLWithPath: CommandLine.arguments[screenshotIndex + 1])
            screenshotOutput = URL(fileURLWithPath: CommandLine.arguments[screenshotIndex + 2])
            handledExternalCommand = true
            let controller = showMainWindow()
            controller.openArchive(url: archive)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self, let output = self.screenshotOutput else { return }
                controller.captureWindow(to: output)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    NSApp.terminate(nil)
                }
            }
            return
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, !self.handledExternalCommand, self.mainWindowControllers.isEmpty else { return }
            self.showMainWindow()
        }
        pendingWindowWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard JobCenter.shared.hasRunningJobs else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "仍有任务正在进行"
        alert.informativeText = "现在退出会中断正在进行的解压或压缩操作。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "继续退出")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if CommandBridge.isCommandURL(url) {
                handledExternalCommand = true
                pendingWindowWorkItem?.cancel()
                handleBridgeCommand(url: url)
            } else if url.isFileURL {
                handledExternalCommand = true
                pendingWindowWorkItem?.cancel()
                handleOpenedFiles([url])
            }
        }
    }

    private var activeMainWindowController: MainWindowController? {
        if let controller = NSApp.keyWindow?.windowController as? MainWindowController,
           mainWindowControllers.contains(where: { $0 === controller }) {
            return controller
        }
        if let controller = NSApp.mainWindow?.windowController as? MainWindowController,
           mainWindowControllers.contains(where: { $0 === controller }) {
            return controller
        }
        return mainWindowControllers.last(where: { $0.window?.isVisible == true }) ?? mainWindowControllers.last
    }

    private func makeMainWindowController() -> MainWindowController {
        let controller = MainWindowController()
        mainWindowControllers.append(controller)
        controller.onWindowClosed = { [weak self, weak controller] (closed: MainWindowController) in
            guard let self else { return }
            let controller = controller ?? closed
            self.mainWindowControllers.removeAll { $0 === controller }
        }
        controller.onOpenArchiveRequest = { [weak self, weak controller] (url: URL) in
            guard let self else { return }
            _ = self.openArchive(url: url, preferredWindow: controller)
        }
        return controller
    }

    @discardableResult
    func showMainWindow() -> MainWindowController {
        if let controller = activeMainWindowController {
            controller.showMainWindow()
            return controller
        }
        let controller = makeMainWindowController()
        controller.showWindow(nil)
        controller.showMainWindow()
        return controller
    }

    @discardableResult
    func openArchive(
        url: URL,
        password: String? = nil,
        preferredWindow: MainWindowController? = nil,
        modeOverride: ArchiveOpenMode? = nil
    ) -> MainWindowController {
        let target = url.standardizedFileURL
        if let existing = mainWindowControllers.first(where: {
            $0.representedArchiveURL?.standardizedFileURL == target
        }) {
            existing.showMainWindow()
            return existing
        }

        let active = preferredWindow ?? activeMainWindowController
        if let active, active.canReuseForNewArchive {
            active.openArchive(url: url, password: password)
            return active
        }

        let controller = makeMainWindowController()
        let mode = modeOverride ?? AppSettings.archiveOpenMode
        if mode == .tab, let anchor = active?.window {
            controller.window?.tabbingMode = .preferred
            controller.window?.tabbingIdentifier = "EzArchiveWindow"
            anchor.tabbingMode = .preferred
            anchor.tabbingIdentifier = "EzArchiveWindow"
            controller.openArchive(url: url, password: password, activate: false)
            anchor.addTabbedWindow(controller.window!, ordered: .above)
            if anchor.tabbedWindows == nil {
                anchor.toggleTabBar(nil)
            }
            controller.showMainWindow()
        } else {
            controller.window?.tabbingMode = .disallowed
            controller.openArchive(url: url, password: password, activate: false)
            if let anchor = active?.window, anchor !== controller.window {
                controller.window?.setFrameOrigin(NSPoint(x: anchor.frame.minX + 24, y: anchor.frame.minY - 24))
            }
            controller.showWindow(nil)
            controller.showMainWindow()
        }
        return controller
    }

    // MARK: - Bridge commands

    private func handleBridgeCommand(url: URL) {
        do {
            let command = try CommandBridge.command(from: url)
            handle(command: command)
        } catch {
            Alert.show(
                title: "无法执行命令",
                message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            )
        }
    }

    private func handleCommandFile(path: String) {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let command = try JSONDecoder().decode(ArchiveCommand.self, from: data)
            handle(command: command)
        } catch {
            Alert.show(
                title: "无法执行命令",
                message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            )
        }
    }

    private func handle(command: ArchiveCommand) {
        let urls = command.paths.map { URL(fileURLWithPath: $0) }
        let archives = urls.filter { ArchiveFormat.isArchive($0) }

        switch command.action {
        case .preview:
            guard let archive = archives.first ?? urls.first else {
                Alert.show(title: "找不到压缩包", message: "要预览的文件已经不存在。")
                return
            }
            _ = openArchive(url: archive)

        case .extract:
            guard !archives.isEmpty else {
                Alert.show(title: "找不到压缩包", message: "要解压的文件已经不存在。")
                return
            }
            JobCenter.shared.extract(
                archives: archives,
                mode: command.destinationMode ?? .sameFolder,
                customDestination: command.destination.map { URL(fileURLWithPath: $0, isDirectory: true) },
                entries: command.entries,
                password: command.password,
                deleteSource: command.deleteSource,
                parentWindow: activeMainWindowController?.window
            )

        case .test:
            guard let archive = archives.first else {
                Alert.show(title: "找不到压缩包", message: "要测试的文件已经不存在。")
                return
            }
            JobCenter.shared.test(archive: archive, password: command.password)

        case .compress:
            guard !urls.isEmpty else {
                Alert.show(title: "找不到文件", message: "选中的项目已经不存在。")
                return
            }
            if command.format == nil {
                let format = command.format.flatMap(ArchiveFormat.init(rawValue:))
                CompressionOptionsWindowController.show(
                    sources: urls,
                    format: format,
                    destination: command.destination.map { URL(fileURLWithPath: $0, isDirectory: true) }
                )
            } else {
                JobCenter.shared.compressFromCommand(command, parentWindow: activeMainWindowController?.window)
            }

        case .newArchive:
            let controller = showMainWindow()
            controller.newArchivePanel()
        }
    }

    private func handleOpenedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let archives = urls.filter { ArchiveFormat.isArchive($0) }
        if archives.count == urls.count {
            for archive in archives {
                _ = openArchive(url: archive)
            }
        } else {
            CompressionOptionsWindowController.show(sources: urls)
        }
    }

    // MARK: - Menu actions

    @objc private func openDocumentAction() {
        showMainWindow().openArchivePanel()
    }

    @objc private func newArchiveAction() {
        showMainWindow().newArchivePanel()
    }

    @objc private func extractSelectedAction() {
        activeMainWindowController?.extractSelected()
    }

    @objc private func extractAllAction() {
        activeMainWindowController?.extractAll()
    }

    @objc private func quickLookAction() {
        activeMainWindowController?.quickLookSelected()
    }

    @objc private func testArchiveAction() {
        activeMainWindowController?.testCurrentArchive()
    }

    @objc private func refreshAction() {
        activeMainWindowController?.refreshCurrentArchive()
    }

    @objc private func revealArchiveAction() {
        activeMainWindowController?.revealCurrentArchive()
    }

    @objc private func findAction() {
        activeMainWindowController?.focusSearch()
    }

    @objc private func showSettingsAction() {
        SettingsWindowController.shared.show()
    }

    @objc private func enableFinderAction() {
        FinderExtensionManager.enable(presentingWindow: activeMainWindowController?.window)
    }

    @objc private func openFinderSettingsAction() {
        FinderExtensionManager.openExtensionsSettings()
    }

    @objc private func showHelpAction() {
        let alert = NSAlert()
        alert.messageText = "Ez易压 使用说明"
        alert.informativeText = """
        • 在 Finder 中右键点击压缩包：选择“预览压缩包内容…”可打开预览窗口。
        • 在 设置 → Finder → 双击压缩包 中，可选择双击时由系统直接解压，或用 Ez易压打开预览。
        • 右键“解压到”二级菜单可把全部内容解压到桌面、文稿、下载或指定位置。
        • 在预览窗口中展开目录，选择需要的文件或文件夹，再点击工具栏“解压”。
        • 选中单个文件后按空格键或点击“预览”，可以用快速预览查看内容。
        • 压缩包内的压缩包可以双击进入；用顶部“返回”逐层回到外层。
        • 右键“复制文件”或按 ⌘C 可把真实文件复制到剪贴板；也可以直接拖到 Finder 或桌面复制。
        • 已打开一个压缩包后，再打开另一个会按“设置 → 通用 → 打开新压缩包时”新建标签页或独立窗口。
        • 选择普通文件或文件夹后右键，可使用“压缩为”二级菜单创建 ZIP 或 7Z。

        Ez易压使用内置的 7-Zip 引擎，支持 ZIP、7Z、RAR、TAR、GZ、BZ2、XZ、DMG 等常见格式。
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let canArchive = activeMainWindowController?.canExtractAll ?? false
        let canSelected = activeMainWindowController?.canExtractSelected ?? false
        let canQuickLook = activeMainWindowController?.canQuickLook ?? false
        switch menuItem.action {
        case #selector(extractSelectedAction):
            return canSelected
        case #selector(extractAllAction), #selector(testArchiveAction),
             #selector(refreshAction), #selector(revealArchiveAction):
            return canArchive
        case #selector(quickLookAction):
            return canQuickLook
        case #selector(findAction):
            return canArchive
        default:
            return true
        }
    }

    // MARK: - Main menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Ez易压")
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "关于 Ez易压", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettingsAction), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        let enableFinder = NSMenuItem(title: "启用 Finder 扩展…", action: #selector(enableFinderAction), keyEquivalent: "")
        enableFinder.target = self
        appMenu.addItem(enableFinder)
        let finderSettings = NSMenuItem(title: "打开 Finder 扩展设置…", action: #selector(openFinderSettingsAction), keyEquivalent: "")
        finderSettings.target = self
        appMenu.addItem(finderSettings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Ez易压", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "显示全部", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Ez易压", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "文件")
        fileMenuItem.submenu = fileMenu
        let open = NSMenuItem(title: "打开压缩包…", action: #selector(openDocumentAction), keyEquivalent: "o")
        open.target = self
        fileMenu.addItem(open)
        let newArchive = NSMenuItem(title: "新建压缩包…", action: #selector(newArchiveAction), keyEquivalent: "N")
        newArchive.keyEquivalentModifierMask = [.command, .shift]
        newArchive.target = self
        fileMenu.addItem(newArchive)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let reveal = NSMenuItem(title: "在 Finder 中显示压缩包", action: #selector(revealArchiveAction), keyEquivalent: "R")
        reveal.keyEquivalentModifierMask = [.command, .shift]
        reveal.target = self
        fileMenu.addItem(reveal)

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let find = NSMenuItem(title: "查找", action: #selector(findAction), keyEquivalent: "f")
        find.target = self
        editMenu.addItem(find)

        let archiveMenuItem = NSMenuItem()
        mainMenu.addItem(archiveMenuItem)
        let archiveMenu = NSMenu(title: "压缩包")
        archiveMenuItem.submenu = archiveMenu
        let extractSelected = NSMenuItem(title: "解压所选项目…", action: #selector(extractSelectedAction), keyEquivalent: "E")
        extractSelected.keyEquivalentModifierMask = [.command, .shift]
        extractSelected.target = self
        archiveMenu.addItem(extractSelected)
        let extractAll = NSMenuItem(title: "全部解压…", action: #selector(extractAllAction), keyEquivalent: "e")
        extractAll.target = self
        archiveMenu.addItem(extractAll)
        archiveMenu.addItem(.separator())
        let quickLook = NSMenuItem(title: "快速预览所选文件", action: #selector(quickLookAction), keyEquivalent: "y")
        quickLook.target = self
        archiveMenu.addItem(quickLook)
        let test = NSMenuItem(title: "测试压缩包", action: #selector(testArchiveAction), keyEquivalent: "t")
        test.target = self
        archiveMenu.addItem(test)
        let refresh = NSMenuItem(title: "刷新", action: #selector(refreshAction), keyEquivalent: "r")
        refresh.target = self
        archiveMenu.addItem(refresh)

        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "显示")
        viewMenuItem.submenu = viewMenu
        let toggleSidebar = NSMenuItem(title: "显示/隐藏边栏", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s")
        toggleSidebar.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(toggleSidebar)
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "进入全屏幕", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "帮助")
        helpMenuItem.submenu = helpMenu
        let help = NSMenuItem(title: "Ez易压 使用说明", action: #selector(showHelpAction), keyEquivalent: "?")
        help.target = self
        helpMenu.addItem(help)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
    }
}
