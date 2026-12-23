import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private let tabs = NSTabViewController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ez 设置"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.toolbarStyle = .preference
        super.init(window: window)
        window.delegate = self

        tabs.tabStyle = .toolbar
        configureTabs()
        window.contentViewController = tabs
        window.setContentSize(NSSize(width: 700, height: 500))
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureTabs() {
        for item in tabs.tabViewItems {
            tabs.removeTabViewItem(item)
        }
        addTab(title: "通用", symbol: "gearshape", viewController: GeneralSettingsPane())
        addTab(title: "元数据", symbol: "eraser", viewController: CrossPlatformSettingsPane())
        addTab(title: "通知", symbol: "bell", viewController: NotificationSettingsPane())
        addTab(title: "Windows", symbol: "pc", viewController: WindowsSettingsPane())
        addTab(title: "Finder", image: finderTabIcon(), viewController: FinderSettingsPane())
    }

    func reloadPanes() {
        let selected = tabs.selectedTabViewItemIndex
        configureTabs()
        tabs.selectedTabViewItemIndex = min(max(0, selected), max(0, tabs.tabViewItems.count - 1))
    }

    private func addTab(
        title: String,
        symbol: String? = nil,
        image: NSImage? = nil,
        viewController: NSViewController
    ) {
        let item = NSTabViewItem(viewController: viewController)
        item.label = title
        item.image = image ?? symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: title) }
        tabs.addTabViewItem(item)
    }

    private func finderTabIcon() -> NSImage? {
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        guard let icon = NSWorkspace.shared.icon(forFile: finderURL.path).copy() as? NSImage else {
            return NSImage(systemSymbolName: "folder", accessibilityDescription: "Finder")
        }
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = false
        return icon
    }

    func show() {
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func selectTab(index: Int) {
        let count = tabs.tabViewItems.count
        guard count > 0 else { return }
        tabs.selectedTabViewItemIndex = min(max(0, index), count - 1)
    }

    func capture(to url: URL) {
        guard let window, let frameView = window.contentView?.superview else { return }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }
}

// MARK: - Base pane

class SettingsPaneViewController: NSViewController {
    let contentStack = NSStackView()
    private var checkboxHandlers: [Int: (Bool) -> Void] = [:]
    private var popupHandlers: [Int: (Int) -> Void] = [:]
    private var buttonHandlers: [Int: () -> Void] = [:]
    private var nextTag = 1

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        view = root

        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 12
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 26),
            contentStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 30),
            contentStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -30),
            contentStack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24)
        ])
    }

    func addHeader(title: String, subtitle: String) {
        let titleLabel = UI.label(title, font: .systemFont(ofSize: 22, weight: .semibold))
        let subtitleLabel = UI.label(subtitle, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, maximumLines: 3)
        subtitleLabel.preferredMaxLayoutWidth = 580
        let stack = NSStackView(views: [titleLabel, subtitleLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        contentStack.addArrangedSubview(stack)
        contentStack.setCustomSpacing(20, after: stack)
    }

    func addSection(_ title: String) {
        let label = UI.label(title, font: .systemFont(ofSize: 11.5, weight: .semibold), color: .secondaryLabelColor)
        contentStack.addArrangedSubview(label)
        contentStack.setCustomSpacing(7, after: label)
    }

    func addSeparator() {
        let box = NSBox()
        box.boxType = .separator
        contentStack.addArrangedSubview(box)
        contentStack.setCustomSpacing(7, after: box)
    }

    @discardableResult
    func addPopupRow(
        title: String,
        detail: String?,
        options: [String],
        selectedIndex: Int,
        onChange: @escaping (Int) -> Void
    ) -> NSPopUpButton {
        let row = NSView()
        let popup = NSPopUpButton()
        popup.addItems(withTitles: options)
        popup.selectItem(at: min(max(0, selectedIndex), max(0, options.count - 1)))
        popup.widthAnchor.constraint(equalToConstant: 210).isActive = true
        popup.translatesAutoresizingMaskIntoConstraints = false

        let tag = nextTag
        nextTag += 1
        popup.tag = tag
        popup.target = self
        popup.action = #selector(popupChanged(_:))
        popupHandlers[tag] = onChange

        let labels = makeLabelStack(title: title, detail: detail)
        let stack = NSStackView(views: [labels, NSView(), popup])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(stack)
        stack.pinEdges(to: row)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
        contentStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        return popup
    }

    func addCheckbox(
        title: String,
        detail: String?,
        isOn: Bool,
        onChange: @escaping (Bool) -> Void
    ) {
        let button = NSButton(checkboxWithTitle: title, target: self, action: #selector(checkboxChanged(_:)))
        button.state = isOn ? .on : .off
        button.font = .systemFont(ofSize: 13)
        let tag = nextTag
        nextTag += 1
        button.tag = tag
        checkboxHandlers[tag] = onChange

        var views: [NSView] = [button]
        if let detail, !detail.isEmpty {
            let detailLabel = UI.label(detail, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, maximumLines: 3)
            detailLabel.preferredMaxLayoutWidth = 590
            let indent = NSView()
            indent.translatesAutoresizingMaskIntoConstraints = false
            indent.widthAnchor.constraint(equalToConstant: 20).isActive = true
            let detailRow = NSStackView(views: [indent, detailLabel])
            detailRow.orientation = .horizontal
            detailRow.alignment = .top
            detailRow.spacing = 0
            detailRow.translatesAutoresizingMaskIntoConstraints = false
            views.append(detailRow)
        }

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        let row = NSView()
        row.addSubview(stack)
        stack.pinEdges(to: row)
        contentStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    func addButtonRow(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        let button = NSButton(title: title, target: self, action: #selector(buttonClicked(_:)))
        button.bezelStyle = .rounded
        if let symbol {
            button.image = UI.symbol(symbol, size: 13)
            button.imagePosition = .imageLeading
        }
        let tag = nextTag
        nextTag += 1
        button.tag = tag
        buttonHandlers[tag] = action

        let row = NSView()
        button.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            button.topAnchor.constraint(equalTo: row.topAnchor),
            button.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        ])
        contentStack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    func addInfoBox(title: String, lines: [String]) {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 0
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = NSSize(width: 14, height: 12)

        let titleLabel = UI.label(title, font: .systemFont(ofSize: 12.5, weight: .medium))
        var labels: [NSView] = [titleLabel]
        for line in lines {
            labels.append(UI.label(line, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, maximumLines: 3))
        }
        let stack = NSStackView(views: labels)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.contentView?.addSubview(stack)
        if let content = box.contentView {
            stack.pinEdges(to: content)
        }
        box.setContentHuggingPriority(.defaultLow, for: .horizontal)
        box.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contentStack.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    }

    func addCustomView(_ view: NSView, height: CGFloat? = nil) {
        view.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        if let height {
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
        }
    }

    private func makeLabelStack(title: String, detail: String?) -> NSStackView {
        var views: [NSView] = [UI.label(title, font: .systemFont(ofSize: 13))]
        if let detail, !detail.isEmpty {
            let detailLabel = UI.label(detail, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, maximumLines: 2)
            detailLabel.preferredMaxLayoutWidth = 410
            views.append(detailLabel)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return stack
    }

    @objc private func checkboxChanged(_ sender: NSButton) {
        checkboxHandlers[sender.tag]?(sender.state == .on)
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        popupHandlers[sender.tag]?(sender.indexOfSelectedItem)
    }

    @objc private func buttonClicked(_ sender: NSButton) {
        buttonHandlers[sender.tag]?()
    }
}

// MARK: - General

final class GeneralSettingsPane: SettingsPaneViewController {
    override func loadView() {
        super.loadView()
        addHeader(title: "通用", subtitle: "设置 Ez 的默认压缩参数和解压行为。")

        addSection("压缩")
        let formats: [(String, ArchiveFormat)] = [
            ("ZIP（兼容性最好）", .zip),
            ("7Z（压缩率更高）", .sevenZip),
            ("TAR.GZ（Linux 常用）", .tarGzip),
            ("TAR.BZ2（Linux 常用）", .tarBzip2),
            ("TAR.XZ（压缩率较高）", .tarXz),
            ("TAR（不压缩）", .tar)
        ]
        addPopupRow(
            title: "默认格式",
            detail: "新建压缩包时预选的格式。",
            options: formats.map(\.0),
            selectedIndex: formats.firstIndex(where: { $0.1 == AppSettings.defaultCompressionFormat }) ?? 0
        ) { index in
            AppSettings.defaultCompressionFormat = formats[min(index, formats.count - 1)].1
        }

        let levels = ["仅存储", "极速", "标准", "较高", "极限"]
        let levelValues = [0, 1, 5, 7, 9]
        let levelIndex = levelValues.firstIndex(of: AppSettings.defaultCompressionLevel) ?? 2
        addPopupRow(
            title: "默认压缩级别",
            detail: "标准级别适合大多数文件。",
            options: levels,
            selectedIndex: levelIndex
        ) { index in
            AppSettings.defaultCompressionLevel = levelValues[min(index, levelValues.count - 1)]
        }

        addSeparator()
        addSection("解压")
        let modes: [(String, DestinationMode)] = [
            ("每次询问", .choose),
            ("压缩包所在文件夹", .sameFolder),
            ("桌面", .desktop),
            ("下载", .downloads)
        ]
        let selectedMode = modes.firstIndex(where: { $0.1 == AppSettings.defaultExtractionMode }) ?? 0
        addPopupRow(
            title: "默认解压位置",
            detail: "点击工具栏“解压”时使用的默认位置。",
            options: modes.map(\.0),
            selectedIndex: selectedMode
        ) { index in
            AppSettings.defaultExtractionMode = modes[min(index, modes.count - 1)].1
        }

        addCheckbox(
            title: "任务完成后自动在 Finder 中显示",
            detail: "解压或压缩完成后，自动打开目标文件夹并选中结果。",
            isOn: AppSettings.autoRevealResults
        ) { value in
            AppSettings.autoRevealResults = value
        }

        addSeparator()
        addSection("窗口")
        let openModes = ArchiveOpenMode.allCases
        addPopupRow(
            title: "打开新压缩包时",
            detail: "已经打开一个压缩包后，再打开另一个路径的压缩包时使用。",
            options: openModes.map(\.displayName),
            selectedIndex: openModes.firstIndex(of: AppSettings.archiveOpenMode) ?? 0
        ) { index in
            AppSettings.archiveOpenMode = openModes[min(index, openModes.count - 1)]
        }

        addSeparator()
        addSection("格式支持")
        let formatNote = UI.label(
            "可创建：ZIP、7Z、TAR、TAR.GZ、TAR.BZ2、TAR.XZ。\n可解压/预览：以上格式，以及 RAR、GZ、BZ2、XZ、ZST、CAB、ISO、DMG 等。\nRAR 是专有格式，Ez 支持解压和预览，但不支持创建。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 4
        )
        formatNote.preferredMaxLayoutWidth = 600
        addCustomView(formatNote)

        addButtonRow("恢复默认设置", symbol: "arrow.counterclockwise") {
            let shouldRestoreArchiveHandler = AppSettings.archiveDoubleClickAction == .openPreview
            AppSettings.reset()
            if shouldRestoreArchiveHandler {
                ArchiveDefaultHandler.restoreSystemDefault { _ in
                    DispatchQueue.main.async {
                        SettingsWindowController.shared.reloadPanes()
                    }
                }
            } else {
                DispatchQueue.main.async {
                    SettingsWindowController.shared.reloadPanes()
                }
            }
        }
    }
}

// MARK: - Cross-platform

final class CrossPlatformSettingsPane: SettingsPaneViewController {
    override func loadView() {
        super.loadView()
        addHeader(title: "macOS 元数据", subtitle: "让压缩包在 Windows、Linux、NAS 或其他设备上不出现 macOS 专用文件。")

        addCheckbox(
            title: "自动排除 macOS 元数据",
            detail: "在压缩时排除 .DS_Store、__MACOSX、._* 等文件；预览和解压时也会自动跳过它们。",
            isOn: AppSettings.excludeMacMetadata
        ) { value in
            AppSettings.excludeMacMetadata = value
        }

        addInfoBox(
            title: "将被忽略的文件和文件夹",
            lines: [
                ".DS_Store  —  Finder 窗口位置和显示设置",
                "__MACOSX  —  macOS 资源分支和扩展属性",
                "._*  —  AppleDouble 文件",
                ".Spotlight-V100、.Trashes、.fseventsd  —  系统索引和回收站数据"
            ]
        )

        addSection("说明")
        let note = UI.label(
            "此设置只影响 Ez 新建的压缩包，以及 Ez 中的预览和解压操作；不会修改磁盘上已有的压缩包。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 4
        )
        note.preferredMaxLayoutWidth = 600
        addCustomView(note)
    }
}

// MARK: - Notifications

final class NotificationSettingsPane: SettingsPaneViewController {
    private let permissionLabel = NSTextField(labelWithString: "系统通知权限：读取中…")

    override func loadView() {
        super.loadView()
        addHeader(title: "完成提示", subtitle: "选择压缩或解压成功后的提示方式；失败时始终显示错误弹窗。")

        addSection("任务成功")
        addPopupRow(
            title: "解压成功后",
            detail: "解压完成时如何提示。",
            options: SuccessNotificationStyle.allCases.map(\.displayName),
            selectedIndex: SuccessNotificationStyle.allCases.firstIndex(of: AppSettings.extractionSuccessStyle) ?? 1
        ) { [weak self] index in
            let style = Self.style(at: index)
            AppSettings.extractionSuccessStyle = style
            if style == .system {
                NotificationManager.shared.requestAuthorizationIfNeeded { _ in
                    self?.refreshPermissionStatus()
                }
            }
        }

        addPopupRow(
            title: "压缩成功后",
            detail: "压缩完成时如何提示。",
            options: SuccessNotificationStyle.allCases.map(\.displayName),
            selectedIndex: SuccessNotificationStyle.allCases.firstIndex(of: AppSettings.compressionSuccessStyle) ?? 1
        ) { [weak self] index in
            let style = Self.style(at: index)
            AppSettings.compressionSuccessStyle = style
            if style == .system {
                NotificationManager.shared.requestAuthorizationIfNeeded { _ in
                    self?.refreshPermissionStatus()
                }
            }
        }

        addInfoBox(
            title: "失败时",
            lines: ["解压或压缩失败时，Ez 始终弹出错误窗口，不受上面的成功提示设置影响。"]
        )

        addSeparator()
        addSection("系统通知")
        permissionLabel.translatesAutoresizingMaskIntoConstraints = false
        permissionLabel.font = .systemFont(ofSize: 12)
        permissionLabel.textColor = .secondaryLabelColor
        addCustomView(permissionLabel)

        addButtonRow("请求通知权限", symbol: "bell.badge") { [weak self] in
            NotificationManager.shared.requestAuthorizationIfNeeded { _ in
                self?.refreshPermissionStatus()
            }
        }
        addButtonRow("打开系统通知设置", symbol: "gearshape") {
            NotificationManager.shared.openSystemSettings()
        }

        let note = UI.label(
            "系统通知需要 macOS 通知权限。若权限被拒绝，成功提示会自动回退为应用内提示；失败仍然始终弹窗。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 3
        )
        note.preferredMaxLayoutWidth = 600
        addCustomView(note)

        refreshPermissionStatus()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appBecameActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private static func style(at index: Int) -> SuccessNotificationStyle {
        let styles = SuccessNotificationStyle.allCases
        return styles[min(max(0, index), styles.count - 1)]
    }

    private func refreshPermissionStatus() {
        NotificationManager.shared.authorizationDescription { [weak self] status in
            self?.permissionLabel.stringValue = "系统通知权限：\(status)"
        }
    }

    @objc private func appBecameActive() {
        refreshPermissionStatus()
    }
}

// MARK: - Windows compatibility

final class WindowsSettingsPane: SettingsPaneViewController {
    override func loadView() {
        super.loadView()
        addHeader(title: "Windows 兼容", subtitle: "处理 Windows 自带解压对文件名编码和命名的限制。")

        addCheckbox(
            title: "默认使用兼容旧版 Windows 自带解压的 ZIP",
            detail: "使用 GBK（CP936）文件名并清除 ZIP UTF-8 标志，适合中文 Windows 资源管理器。仅对 ZIP 生效，不支持密码。",
            isOn: AppSettings.defaultLegacyWindowsZip
        ) { value in
            AppSettings.defaultLegacyWindowsZip = value
        }

        addCheckbox(
            title: "压缩前检测 Windows 不兼容文件名",
            detail: "检测 Windows 非法字符、保留名称、结尾点/空格、大小写冲突和符号链接，并在压缩设置中提示。",
            isOn: AppSettings.checkWindowsNames
        ) { value in
            AppSettings.checkWindowsNames = value
        }

        addInfoBox(
            title: "如何选择",
            lines: [
                "中文 Windows 系统自带解压：建议启用旧版 Windows 兼容 ZIP。",
                "Windows 7-Zip / WinRAR、macOS、Linux：推荐标准 ZIP（UTF-8），不要启用旧版模式。",
                "旧版模式会改写压缩包内的文件名以避免 Windows 解压缺失，但不会修改磁盘上的原文件。"
            ]
        )

        let note = UI.label(
            "旧版 Windows 兼容 ZIP 在 macOS 或非中文 Windows 上可能显示为乱码，这是 CP936 与 UTF-8 的差异，不代表文件损坏。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 3
        )
        note.preferredMaxLayoutWidth = 600
        addCustomView(note)
    }
}

// MARK: - Finder

final class FinderSettingsPane: SettingsPaneViewController {
    private let statusIcon = NSImageView()
    private let statusTitle = NSTextField(labelWithString: "")
    private let statusDetail = NSTextField(labelWithString: "")
    private let doubleClickActions = ArchiveDoubleClickAction.allCases
    private var doubleClickPopup = NSPopUpButton()
    private let doubleClickStatus = NSTextField(labelWithString: "")

    override func loadView() {
        super.loadView()
        addHeader(title: "Finder 集成", subtitle: "双击打开方式、右键菜单和解压/压缩操作的状态与修复。")

        let card = NSView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 10
        card.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        statusIcon.translatesAutoresizingMaskIntoConstraints = false
        statusTitle.translatesAutoresizingMaskIntoConstraints = false
        statusTitle.font = .systemFont(ofSize: 14, weight: .medium)
        statusDetail.translatesAutoresizingMaskIntoConstraints = false
        statusDetail.font = .systemFont(ofSize: 11.5)
        statusDetail.textColor = .secondaryLabelColor
        statusDetail.maximumNumberOfLines = 3
        statusDetail.lineBreakMode = .byWordWrapping
        card.addSubview(statusIcon)
        card.addSubview(statusTitle)
        card.addSubview(statusDetail)

        NSLayoutConstraint.activate([
            statusIcon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            statusIcon.topAnchor.constraint(equalTo: card.topAnchor, constant: 15),
            statusIcon.widthAnchor.constraint(equalToConstant: 24),
            statusIcon.heightAnchor.constraint(equalToConstant: 24),
            statusTitle.leadingAnchor.constraint(equalTo: statusIcon.trailingAnchor, constant: 10),
            statusTitle.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            statusTitle.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            statusDetail.leadingAnchor.constraint(equalTo: statusTitle.leadingAnchor),
            statusDetail.topAnchor.constraint(equalTo: statusTitle.bottomAnchor, constant: 3),
            statusDetail.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            statusDetail.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        addCustomView(card)

        addButtonRow("修复 Finder 集成", symbol: "wrench.and.screwdriver") { [weak self] in
            FinderExtensionManager.repair(presentingWindow: self?.view.window)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.refreshStatus() }
        }
        addButtonRow("打开系统扩展设置", symbol: "gearshape") {
            FinderExtensionManager.openExtensionsSettings()
        }

        addCheckbox(
            title: "扩展未启用时在欢迎页显示提示",
            detail: "关闭后欢迎页不再显示 Finder 启用提示；可在这里重新开启。",
            isOn: !AppSettings.finderWelcomePromptDismissed
        ) { value in
            AppSettings.finderWelcomePromptDismissed = !value
        }

        let note = UI.label(
            "在 Finder 中右键点击压缩包或普通文件，即可看到 Ez 的二级菜单。若菜单未出现，点击“修复 Finder 集成”，必要时重启 Finder。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 4
        )
        note.preferredMaxLayoutWidth = 600
        addCustomView(note)

        addSeparator()
        addSection("双击压缩包")

        doubleClickPopup = addPopupRow(
            title: "双击压缩包时",
            detail: "macOS 默认会调用“归档实用工具”直接解压。选择“在 Ez 中打开预览”会把压缩包的默认打开方式改为 Ez，双击时先预览内容，不直接解压。",
            options: doubleClickActions.map(\.displayName),
            selectedIndex: doubleClickActions.firstIndex(of: AppSettings.archiveDoubleClickAction) ?? 0
        ) { [weak self] index in
            self?.doubleClickActionChanged(index)
        }

        doubleClickStatus.translatesAutoresizingMaskIntoConstraints = false
        doubleClickStatus.font = .systemFont(ofSize: 11.5)
        doubleClickStatus.textColor = .secondaryLabelColor
        doubleClickStatus.maximumNumberOfLines = 2
        doubleClickStatus.lineBreakMode = .byWordWrapping
        addCustomView(doubleClickStatus)

        let doubleClickNote = UI.label(
            "只调整 ZIP、7Z、RAR、TAR、GZ 等压缩包的默认打开方式；DMG、ISO、EPUB、JAR 仍由系统应用打开。关闭后会恢复启用前的默认打开方式。",
            font: .systemFont(ofSize: 11.5),
            color: .secondaryLabelColor,
            maximumLines: 3
        )
        doubleClickNote.preferredMaxLayoutWidth = 600
        addCustomView(doubleClickNote)

        refreshStatus()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appBecameActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func appBecameActive() {
        refreshStatus()
    }

    private func refreshStatus() {
        refreshDoubleClickStatus()

        let enabled = FinderExtensionManager.isEnabled
        if enabled {
            statusIcon.image = UI.symbol("checkmark.circle.fill", size: 23, weight: .medium)
            statusIcon.contentTintColor = .systemGreen
            statusTitle.stringValue = "Finder 右键菜单已启用"
            statusDetail.stringValue = "在 Finder 中选择文件后右键，就可以使用 Ez 的预览、解压和压缩功能。"
        } else {
            statusIcon.image = UI.symbol("exclamationmark.triangle.fill", size: 21, weight: .medium)
            statusIcon.contentTintColor = .systemOrange
            statusTitle.stringValue = "Finder 右键菜单未启用"
            statusDetail.stringValue = "请点击“修复 Finder 集成”，然后在系统设置的 Finder 扩展中勾选 Ez。"
        }
    }

    private func refreshDoubleClickStatus() {
        guard let target = ArchiveDefaultHandler.primaryTarget else {
            doubleClickStatus.stringValue = ""
            return
        }

        let isEz = ArchiveDefaultHandler.isEzDefault(for: target.type)
        let currentName = ArchiveDefaultHandler.currentDefaultName(for: target.type)
        let desired = AppSettings.archiveDoubleClickAction

        if desired == .openPreview, isEz {
            doubleClickStatus.stringValue = "当前 ZIP 双击打开方式：Ez（打开预览）"
            doubleClickStatus.textColor = .secondaryLabelColor
        } else if desired == .openPreview {
            doubleClickStatus.stringValue = "当前 ZIP 双击打开方式：\(currentName)。设置尚未生效，请先选择其他选项，再选回“在 Ez 中打开预览”。"
            doubleClickStatus.textColor = .systemOrange
        } else if isEz {
            doubleClickStatus.stringValue = "当前 ZIP 双击打开方式：Ez。若希望由系统直接解压，请在 Finder 的“显示简介 → 打开方式”中选择“归档实用工具”。"
            doubleClickStatus.textColor = .systemOrange
        } else {
            doubleClickStatus.stringValue = "当前 ZIP 双击打开方式：\(currentName)（系统直接解压）"
            doubleClickStatus.textColor = .secondaryLabelColor
        }
    }

    private func doubleClickActionChanged(_ index: Int) {
        let action = doubleClickActions[min(max(0, index), doubleClickActions.count - 1)]
        doubleClickPopup.isEnabled = false

        switch action {
        case .openPreview:
            ArchiveDefaultHandler.applyPreviewDefault { [weak self] result in
                guard result.failures.isEmpty else {
                    ArchiveDefaultHandler.restoreSystemDefault { [weak self] _ in
                        AppSettings.archiveDoubleClickAction = .systemDefault
                        self?.doubleClickPopup.selectItem(at: 0)
                        self?.doubleClickPopup.isEnabled = true
                        self?.refreshDoubleClickStatus()
                        Alert.show(
                            title: "无法设为默认打开方式",
                            message: "以下格式没有设置成功：\n" + result.failures.joined(separator: "\n"),
                            window: self?.view.window
                        )
                    }
                    return
                }
                AppSettings.archiveDoubleClickAction = .openPreview
                self?.doubleClickPopup.isEnabled = true
                self?.refreshDoubleClickStatus()
            }

        case .systemDefault:
            ArchiveDefaultHandler.restoreSystemDefault { [weak self] result in
                AppSettings.archiveDoubleClickAction = .systemDefault
                self?.doubleClickPopup.isEnabled = true
                self?.refreshDoubleClickStatus()
                if !result.failures.isEmpty {
                    Alert.show(
                        title: "无法完全恢复系统默认",
                        message: "以下格式没有恢复成功：\n" + result.failures.joined(separator: "\n"),
                        window: self?.view.window
                    )
                }
            }
        }
    }
}
