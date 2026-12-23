import AppKit

final class CompressionOptionsWindowController: NSWindowController, NSWindowDelegate {
    private static var activeControllers: [CompressionOptionsWindowController] = []

    private let sources: [URL]
    private var destinationDirectory: URL
    private let formatPopup = NSPopUpButton()
    private let levelPopup = NSPopUpButton()
    private let nameField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let destinationLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(labelWithString: "")
    private let legacyCheckbox = NSButton()
    private let compatibilityLabel = NSTextField(labelWithString: "")
    private var compatibilityIssues: [String] = []

    private let formats: [ArchiveFormat] = [.zip, .sevenZip, .tarGzip, .tarBzip2, .tarXz, .tar]
    private let levels: [(String, Int)] = [
        ("仅存储", 0),
        ("极速", 1),
        ("标准", 5),
        ("较高", 7),
        ("极限", 9)
    ]

    @discardableResult
    static func show(sources: [URL], format: ArchiveFormat? = nil, destination: URL? = nil) -> CompressionOptionsWindowController? {
        guard !sources.isEmpty else { return nil }
        let controller = CompressionOptionsWindowController(sources: sources, format: format, destination: destination)
        activeControllers.append(controller)
        controller.showWindow(nil)
        controller.window?.center()
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return controller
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

    private init(sources: [URL], format: ArchiveFormat?, destination: URL?) {
        self.sources = sources
        let parent = sources.count == 1 ? sources[0].deletingLastPathComponent() : FileName.commonParent(of: sources)
        self.destinationDirectory = destination ?? parent

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.tabbingMode = .disallowed
        window.title = "新建压缩包"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent(initialFormat: format ?? AppSettings.defaultCompressionFormat)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildContent(initialFormat: ArchiveFormat) {
        guard let window else { return }
        let container = NSView()
        window.contentView = container

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = UI.symbol("archivebox.fill", size: 32)
        icon.contentTintColor = .controlAccentColor
        icon.widthAnchor.constraint(equalToConstant: 42).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 42).isActive = true

        let title = NSTextField(labelWithString: "创建压缩包")
        title.font = .systemFont(ofSize: 19, weight: .semibold)
        let subtitle = NSTextField(labelWithString: "\(sources.count) 个项目")
        subtitle.font = .systemFont(ofSize: 11.5)
        subtitle.textColor = .secondaryLabelColor
        let titleStack = NSStackView(views: [title, subtitle])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2

        let header = NSStackView(views: [icon, titleStack])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 12
        header.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(header)

        for format in formats {
            formatPopup.addItem(withTitle: formatTitle(format))
        }
        if let menu = formatPopup.menu {
            menu.addItem(.separator())
            let rarItem = NSMenuItem(title: "RAR（仅解压，不能创建）", action: nil, keyEquivalent: "")
            rarItem.isEnabled = false
            menu.addItem(rarItem)
        }
        if let index = formats.firstIndex(of: initialFormat) {
            formatPopup.selectItem(at: index)
        }
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        formatPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true

        for (title, _) in levels {
            levelPopup.addItem(withTitle: title)
        }
        if let levelIndex = levels.firstIndex(where: { $0.1 == AppSettings.defaultCompressionLevel }) {
            levelPopup.selectItem(at: levelIndex)
        } else {
            levelPopup.selectItem(at: 2)
        }
        levelPopup.widthAnchor.constraint(equalToConstant: 150).isActive = true

        nameField.stringValue = defaultBaseName()
        nameField.placeholderString = "压缩包名称"
        nameField.widthAnchor.constraint(equalToConstant: 300).isActive = true

        passwordField.placeholderString = "留空表示不加密"
        passwordField.widthAnchor.constraint(equalToConstant: 300).isActive = true

        let chooseButton = NSButton(title: "选择…", target: self, action: #selector(chooseDestination))
        chooseButton.bezelStyle = .rounded
        chooseButton.controlSize = .small
        destinationLabel.font = .systemFont(ofSize: 11.5)
        destinationLabel.textColor = .secondaryLabelColor
        destinationLabel.lineBreakMode = .byTruncatingMiddle
        destinationLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let destinationRow = NSStackView(views: [destinationLabel, chooseButton])
        destinationRow.orientation = .horizontal
        destinationRow.spacing = 8
        destinationRow.alignment = .centerY
        destinationRow.widthAnchor.constraint(equalToConstant: 330).isActive = true

        noteLabel.font = .systemFont(ofSize: 11)
        noteLabel.textColor = .tertiaryLabelColor
        noteLabel.maximumNumberOfLines = 2
        noteLabel.lineBreakMode = .byWordWrapping
        noteLabel.stringValue = "7Z 支持 AES-256 加密并隐藏文件名；ZIP 兼容性更广。"

        legacyCheckbox.setButtonType(.switch)
        legacyCheckbox.title = "兼容旧版 Windows 自带解压（GBK 文件名）"
        legacyCheckbox.font = .systemFont(ofSize: 11.5)
        legacyCheckbox.target = self
        legacyCheckbox.action = #selector(legacyChanged)
        legacyCheckbox.state = AppSettings.defaultLegacyWindowsZip ? .on : .off
        if AppSettings.defaultLegacyWindowsZip {
            if let zipIndex = formats.firstIndex(of: .zip) {
                formatPopup.selectItem(at: zipIndex)
            }
            formatPopup.isEnabled = false
        }
        legacyCheckbox.widthAnchor.constraint(equalToConstant: 330).isActive = true

        compatibilityLabel.font = .systemFont(ofSize: 10.5)
        compatibilityLabel.textColor = .secondaryLabelColor
        compatibilityLabel.maximumNumberOfLines = 2
        compatibilityLabel.lineBreakMode = .byWordWrapping
        compatibilityLabel.preferredMaxLayoutWidth = 330
        compatibilityLabel.widthAnchor.constraint(equalToConstant: 330).isActive = true
        compatibilityLabel.stringValue = "文件名检查：正在检查…"

        let grid = NSGridView(views: [
            [formLabel("格式"), formatPopup],
            [formLabel("压缩级别"), levelPopup],
            [formLabel("名称"), nameField],
            [formLabel("保存到"), destinationRow],
            [formLabel("密码"), passwordField],
            [NSGridCell.emptyContentView, noteLabel],
            [NSGridCell.emptyContentView, legacyCheckbox],
            [NSGridCell.emptyContentView, compatibilityLabel]
        ])
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 74
        grid.column(at: 1).xPlacement = .leading
        container.addSubview(grid)

        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancelTapped))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        let createButton = NSButton(title: "创建", target: self, action: #selector(createTapped))
        createButton.bezelStyle = .rounded
        createButton.keyEquivalent = "\r"
        let buttonStack = NSStackView(views: [cancelButton, createButton])
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 8
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(buttonStack)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            header.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -22),
            grid.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -22),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: buttonStack.topAnchor, constant: -12),
            buttonStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            buttonStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -18)
        ])

        refreshDestinationLabel()
        updateNote()
        updateFormatControls()
        scanCompatibility()
    }

    private func formatTitle(_ format: ArchiveFormat) -> String {
        switch format {
        case .zip: return "ZIP（兼容性最好）"
        case .sevenZip: return "7Z（压缩率更高）"
        case .tarGzip: return "TAR.GZ（Linux 常用）"
        case .tarBzip2: return "TAR.BZ2（Linux 常用）"
        case .tarXz: return "TAR.XZ（压缩率较高）"
        case .tar: return "TAR（不压缩）"
        default: return format.displayName
        }
    }

    private func formLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func defaultBaseName() -> String {
        guard let first = sources.first else { return "归档" }
        if sources.count > 1 { return "归档" }
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: first.path, isDirectory: &isDirectory)
        if isDirectory.boolValue { return first.lastPathComponent }
        let base = (first.lastPathComponent as NSString).deletingPathExtension
        return base.isEmpty ? first.lastPathComponent : base
    }

    private var selectedFormat: ArchiveFormat {
        let index = formatPopup.indexOfSelectedItem
        guard index >= 0, index < formats.count else { return .zip }
        return formats[index]
    }

    @objc private func formatChanged() {
        updateNote()
        updateFormatControls()
    }

    @objc private func legacyChanged() {
        if legacyCheckbox.state == .on {
            if let zipIndex = formats.firstIndex(of: .zip) {
                formatPopup.selectItem(at: zipIndex)
            }
            formatPopup.isEnabled = false
        } else {
            formatPopup.isEnabled = true
        }
        updateNote()
        updateFormatControls()
        updateCompatibilityLabel()
    }

    private func updateFormatControls() {
        let legacy = legacyCheckbox.state == .on
        let supportsPassword = selectedFormat.supportsPassword && !legacy
        passwordField.isEnabled = supportsPassword
        if legacy {
            passwordField.stringValue = ""
            passwordField.placeholderString = "旧版 Windows 兼容模式不支持密码"
        } else if !selectedFormat.supportsPassword {
            passwordField.stringValue = ""
            passwordField.placeholderString = "TAR 格式不支持密码加密"
        } else {
            passwordField.placeholderString = "留空表示不加密"
        }
        levelPopup.isEnabled = !selectedFormat.isTarContainer
        formatPopup.isEnabled = !legacy
    }

    private func updateNote() {
        if legacyCheckbox.state == .on {
            noteLabel.stringValue = "旧版模式使用 GBK 文件名并清除 UTF-8 标志，适合中文 Windows 自带解压；非中文 Windows/macOS 可能显示异常。"
            return
        }
        switch selectedFormat {
        case .zip:
            noteLabel.stringValue = "ZIP 兼容性最广，适合发送给 Windows 用户或上传网站；支持密码加密。"
        case .sevenZip:
            noteLabel.stringValue = "7Z 支持 AES-256 加密并隐藏文件名，推荐用于私密资料。"
        case .tarGzip:
            noteLabel.stringValue = "TAR.GZ 在 Linux、macOS、NAS 上都很常见；不支持密码加密。"
        case .tarBzip2:
            noteLabel.stringValue = "TAR.BZ2 适合 Linux 环境；不支持密码加密。"
        case .tarXz:
            noteLabel.stringValue = "TAR.XZ 压缩率较高，适合归档和分发；不支持密码加密。"
        case .tar:
            noteLabel.stringValue = "TAR 只打包不压缩，适合需要保留目录结构的场景；不支持密码加密。"
        default:
            noteLabel.stringValue = "选择压缩包格式。"
        }
    }

    private func scanCompatibility() {
        guard AppSettings.checkWindowsNames else {
            compatibilityIssues = []
            compatibilityLabel.textColor = .secondaryLabelColor
            compatibilityLabel.stringValue = legacyCheckbox.state == .on
                ? "旧版 Windows 兼容模式会自动替换 Windows 不兼容名称。"
                : "文件名检查已在设置中关闭。"
            return
        }
        let sources = self.sources
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let issues = WindowsZip.scan(sources)
            DispatchQueue.main.async {
                self?.compatibilityIssues = issues
                self?.updateCompatibilityLabel()
            }
        }
    }

    private func updateCompatibilityLabel() {
        let legacy = legacyCheckbox.state == .on
        guard AppSettings.checkWindowsNames else {
            compatibilityLabel.textColor = .secondaryLabelColor
            compatibilityLabel.stringValue = legacy
                ? "旧版 Windows 兼容模式会自动替换 Windows 不兼容名称。"
                : "文件名检查已在设置中关闭。"
            return
        }
        if compatibilityIssues.isEmpty {
            compatibilityLabel.textColor = .secondaryLabelColor
            compatibilityLabel.stringValue = "文件名检查：未发现 Windows 不兼容名称。"
        } else if legacy {
            compatibilityLabel.textColor = .secondaryLabelColor
            compatibilityLabel.stringValue = "检测到 \(compatibilityIssues.count) 个 Windows 不兼容名称；旧版模式会在压缩包内自动替换。"
        } else {
            compatibilityLabel.textColor = .systemOrange
            compatibilityLabel.stringValue = "检测到 \(compatibilityIssues.count) 个 Windows 不兼容名称，可能导致解压缺失；建议启用旧版 Windows 兼容模式。"
        }
    }

    private func refreshDestinationLabel() {
        destinationLabel.stringValue = destinationDirectory.path
        destinationLabel.toolTip = destinationDirectory.path
    }

    @objc private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.title = "选择保存位置"
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destinationDirectory
        if panel.runModal() == .OK, let url = panel.url {
            destinationDirectory = url
            refreshDestinationLabel()
        }
    }

    @objc private func createTapped() {
        let rawName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else {
            Alert.show(title: "请输入名称", message: "压缩包名称不能为空。", window: window)
            return
        }

        let base: String
        if rawName.lowercased().hasSuffix(".\(selectedFormat.creationExtension)") {
            base = String(rawName.dropLast(selectedFormat.creationExtension.count + 1))
        } else {
            base = rawName
        }
        guard !base.isEmpty else {
            Alert.show(title: "请输入名称", message: "压缩包名称不能为空。", window: window)
            return
        }

        let output = FileName.archiveOutputURL(in: destinationDirectory, base: base, format: selectedFormat)
        let password = passwordField.stringValue.isEmpty ? nil : passwordField.stringValue
        let level = levels[max(0, levelPopup.indexOfSelectedItem)].1
        let sources = self.sources
        // Open the job window first: if this options window is the last window,
        // closing first could trigger application termination.
        JobCenter.shared.compress(
            sources: sources,
            destination: output,
            format: selectedFormat,
            level: level,
            password: password,
            legacyWindowsZip: legacyCheckbox.state == .on
        )
        close()
    }

    @objc private func cancelTapped() {
        close()
    }

    func windowWillClose(_ notification: Notification) {
        CompressionOptionsWindowController.activeControllers.removeAll { $0 === self }
    }
}
