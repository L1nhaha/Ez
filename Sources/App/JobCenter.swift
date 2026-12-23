import AppKit

final class JobWindowController: NSWindowController, NSWindowDelegate {
    var onCancel: (() -> Void)?
    var onReveal: (() -> Void)?
    var onClose: (() -> Void)?

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let progressView = NSProgressIndicator()
    private let revealButton = NSButton()
    private let closeButton = NSButton()
    private let cancelButton = NSButton()
    private(set) var isRunning = true

    init(title: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 196),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.tabbingMode = .disallowed
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildContent() {
        guard let window else { return }
        let container = NSView()
        window.contentView = container

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = UI.symbol("archivebox", size: 34, weight: .regular)
        iconView.contentTintColor = .controlAccentColor

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle

        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.font = .systemFont(ofSize: 11.5)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.maximumNumberOfLines = 2
        detailLabel.cell?.wraps = true

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.style = .bar
        progressView.isIndeterminate = true
        progressView.minValue = 0
        progressView.maxValue = 100
        progressView.controlSize = .small
        progressView.startAnimation(nil)

        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.title = "取消"
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.title = "完成"
        closeButton.bezelStyle = .rounded
        closeButton.target = self
        closeButton.action = #selector(closeTapped)
        closeButton.isHidden = true

        revealButton.translatesAutoresizingMaskIntoConstraints = false
        revealButton.title = "在 Finder 中显示"
        revealButton.bezelStyle = .rounded
        revealButton.target = self
        revealButton.action = #selector(revealTapped)
        revealButton.isHidden = true

        container.addSubview(iconView)
        container.addSubview(titleLabel)
        container.addSubview(detailLabel)
        container.addSubview(progressView)
        container.addSubview(cancelButton)
        container.addSubview(closeButton)
        container.addSubview(revealButton)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            iconView.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 13),
            titleLabel.topAnchor.constraint(equalTo: iconView.topAnchor, constant: 1),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            progressView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 22),
            progressView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -22),
            progressView.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 20),
            progressView.heightAnchor.constraint(equalToConstant: 8),
            revealButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            revealButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -18),
            closeButton.trailingAnchor.constraint(equalTo: revealButton.leadingAnchor, constant: -8),
            closeButton.centerYAnchor.constraint(equalTo: revealButton.centerYAnchor),
            cancelButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20),
            cancelButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -18)
        ])
    }

    func present() {
        guard let window else { return }
        window.standardWindowButton(.closeButton)?.isEnabled = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func update(title: String, detail: String, progress: Double?) {
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        if let progress {
            progressView.stopAnimation(nil)
            progressView.isIndeterminate = false
            progressView.doubleValue = min(100, max(0, progress * 100))
        } else {
            progressView.isIndeterminate = true
            progressView.startAnimation(nil)
        }
    }

    func finishSuccess(title: String, detail: String, revealTitle: String = "在 Finder 中显示") {
        isRunning = false
        window?.title = title
        iconView.image = UI.symbol("checkmark.circle.fill", size: 38, weight: .medium)
        iconView.contentTintColor = .systemGreen
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        progressView.stopAnimation(nil)
        progressView.isHidden = true
        cancelButton.isHidden = true
        revealButton.isHidden = false
        revealButton.title = revealTitle
        closeButton.isHidden = false
        window?.standardWindowButton(.closeButton)?.isEnabled = true
        window?.makeKeyAndOrderFront(nil)
        NSApp.requestUserAttention(.informationalRequest)
    }

    func finishFailure(title: String, detail: String) {
        isRunning = false
        window?.title = title
        iconView.image = UI.symbol("xmark.circle.fill", size: 38, weight: .medium)
        iconView.contentTintColor = .systemRed
        titleLabel.stringValue = title
        detailLabel.stringValue = detail
        progressView.stopAnimation(nil)
        progressView.isHidden = true
        cancelButton.isHidden = true
        revealButton.isHidden = true
        closeButton.isHidden = false
        window?.standardWindowButton(.closeButton)?.isEnabled = true
        window?.makeKeyAndOrderFront(nil)
        NSApp.requestUserAttention(.criticalRequest)
    }

    @objc private func cancelTapped() {
        cancelButton.isEnabled = false
        detailLabel.stringValue = "正在取消…"
        onCancel?()
    }

    @objc private func revealTapped() {
        onReveal?()
    }

    @objc private func closeTapped() {
        close()
    }

    /// Used when the success presentation style is "no prompt" or a system
    /// notification. The window is still in its running state, so a plain
    /// close() would be intercepted as a cancel by windowShouldClose.
    func dismissAfterSuccess() {
        isRunning = false
        close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isRunning {
            cancelTapped()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

final class JobCenter {
    static let shared = JobCenter()

    private var jobs: [JobWindowController] = []
    private var engine = ArchiveEngine.shared

    private init() {}

    var hasRunningJobs: Bool {
        jobs.contains(where: \.isRunning)
    }

    // MARK: - Extraction

    func extract(
        archives: [URL],
        mode: DestinationMode,
        customDestination: URL? = nil,
        entries: [String]? = nil,
        password: String? = nil,
        deleteSource: Bool = false,
        parentWindow: NSWindow? = nil
    ) {
        guard !archives.isEmpty else { return }

        let baseDirectory: URL?
        switch mode {
        case .choose:
            baseDirectory = chooseDirectory(
                title: "选择解压位置",
                message: "压缩包会解压到所选位置下的同名文件夹中。",
                parentWindow: parentWindow
            )
        case .desktop, .documents, .downloads:
            baseDirectory = DirectoryResolver.directory(for: mode, archive: archives[0])
        case .sameFolder:
            // Each archive resolves to its own parent in runArchive.
            baseDirectory = nil
        case .custom:
            baseDirectory = customDestination
        }
        if baseDirectory == nil && mode != .sameFolder { return }

        let job = makeJob(title: "正在解压")
        job.update(title: "准备解压", detail: jobDetail(for: archives), progress: nil)
        jobs.append(job)
        job.onClose = { [weak self] in self?.remove(job) }
        job.onCancel = { [weak self] in self?.engine.cancel() }
        job.present()

        var revealTarget: URL?

        func runArchive(at index: Int, currentPassword: String?) {
            guard index < archives.count else {
                let detail: String
                if let revealTarget {
                    detail = archives.count == 1
                        ? "已解压到 \(revealTarget.path)"
                        : "\(archives.count) 个压缩包已完成解压。"
                } else {
                    detail = "解压完成。"
                }
                self.presentSuccess(
                    job: job,
                    title: "解压完成",
                    detail: detail,
                    revealURL: revealTarget,
                    style: AppSettings.extractionSuccessStyle
                )
                return
            }

            let archive = archives[index]
            let destinationBase: URL
            if let baseDirectory {
                destinationBase = baseDirectory
            } else {
                destinationBase = archive.deletingLastPathComponent()
            }
            try? FileManager.default.createDirectory(at: destinationBase, withIntermediateDirectories: true)
            let staging = FileName.uniqueURL(
                in: destinationBase,
                preferredName: ".ez-staging-\(UUID().uuidString)",
                isDirectory: true
            )
            job.update(
                title: "正在解压 \(archive.lastPathComponent)",
                detail: archives.count > 1 ? "第 \(index + 1) / \(archives.count) 个压缩包" : "解压到 \(destinationBase.path)",
                progress: nil
            )

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                do {
                    _ = try self.engine.extract(
                        archiveURL: archive,
                        entries: entries ?? [],
                        destination: staging,
                        password: currentPassword,
                        progress: { value in
                            guard let value else { return }
                            DispatchQueue.main.async {
                                job.update(
                                    title: "正在解压 \(archive.lastPathComponent)",
                                    detail: archives.count > 1 ? "第 \(index + 1) / \(archives.count) 个压缩包" : "解压到 \(destinationBase.path)",
                                    progress: value
                                )
                            }
                        }
                    )

                    let finalURL = try self.moveExtractedContents(from: staging, into: destinationBase, archive: archive)
                    revealTarget = finalURL

                    if deleteSource {
                        _ = try? FileManager.default.trashItem(at: archive, resultingItemURL: nil)
                    }
                    DispatchQueue.main.async {
                        runArchive(at: index + 1, currentPassword: currentPassword)
                    }
                } catch {
                    try? FileManager.default.removeItem(at: staging)
                    DispatchQueue.main.async {
                        self.handleExtractionError(
                            error,
                            archive: archive,
                            job: job,
                            retry: { newPassword in
                                runArchive(at: index, currentPassword: newPassword)
                            },
                            cancel: {
                                job.finishFailure(title: "已取消", detail: "没有完成解压。")
                            }
                        )
                    }
                }
            }
        }

        runArchive(at: 0, currentPassword: password)
    }

    /// Extract into a hidden staging directory, then move the result into place.
    /// This preserves a single archive root folder (so "设计资料.zip" does not
    /// become "设计资料/设计资料"), while flat archives still get a clean folder.
    private func moveExtractedContents(from staging: URL, into base: URL, archive: URL) throws -> URL {
        let manager = FileManager.default
        let contents = try manager.contentsOfDirectory(
            at: staging,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        if contents.count == 1,
           let only = contents.first,
           (try? only.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let destination = FileName.uniqueURL(in: base, preferredName: only.lastPathComponent, isDirectory: true)
            try manager.moveItem(at: only, to: destination)
            try? manager.removeItem(at: staging)
            return destination
        }

        let baseName = ArchiveFormat.baseName(for: archive)
        let destination = FileName.uniqueURL(in: base, preferredName: baseName, isDirectory: true)
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in contents {
            try manager.moveItem(at: item, to: destination.appendingPathComponent(item.lastPathComponent))
        }
        try? manager.removeItem(at: staging)
        return destination
    }

    private func presentSuccess(
        job: JobWindowController,
        title: String,
        detail: String,
        revealURL: URL?,
        style: SuccessNotificationStyle
    ) {
        job.onReveal = {
            if let revealURL {
                NSWorkspace.shared.activateFileViewerSelecting([revealURL])
            }
        }

        if AppSettings.autoRevealResults, let revealURL {
            NSWorkspace.shared.activateFileViewerSelecting([revealURL])
        }

        switch style {
        case .inApp:
            job.finishSuccess(title: title, detail: detail)
        case .none:
            job.dismissAfterSuccess()
        case .system:
            job.update(title: title, detail: "正在发送系统通知…", progress: nil)
            NotificationManager.shared.postSuccess(
                title: "Ez易压 · \(title)",
                body: detail,
                revealURL: revealURL
            ) { [weak job] delivered in
                guard let job else { return }
                if delivered {
                    job.dismissAfterSuccess()
                } else {
                    job.finishSuccess(
                        title: title,
                        detail: detail + "\n\n系统通知未获授权，已改为应用内提示。"
                    )
                }
            }
        }
    }

    private func handleExtractionError(
        _ error: Error,
        archive: URL,
        job: JobWindowController,
        retry: @escaping (String?) -> Void,
        cancel: @escaping () -> Void
    ) {
        if let archiveError = error as? ArchiveEngineError,
           case .passwordRequired = archiveError {
            if let entered = PasswordPrompt.ask(
                title: "“\(archive.lastPathComponent)”需要密码",
                message: "请输入密码。密码只会在本次解压操作中使用。"
            ) {
                job.update(title: "正在解压 \(archive.lastPathComponent)", detail: "正在验证密码…", progress: nil)
                retry(entered)
            } else {
                cancel()
            }
            return
        }

        if let archiveError = error as? ArchiveEngineError,
           case .cancelled = archiveError {
            job.finishFailure(title: "已取消", detail: "没有完成解压。")
            return
        }

        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        job.finishFailure(title: "解压失败", detail: message)
    }

    // MARK: - Test

    func test(archive: URL, password: String? = nil) {
        let job = makeJob(title: "正在测试压缩包")
        jobs.append(job)
        job.onClose = { [weak self] in self?.remove(job) }
        job.onCancel = { [weak self] in self?.engine.cancel() }
        job.update(title: "正在测试 \(archive.lastPathComponent)", detail: "检查压缩包完整性和密码。", progress: nil)
        job.present()

        func run(with password: String?) {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                do {
                    try self.engine.test(archiveURL: archive, password: password)
                    DispatchQueue.main.async {
                        job.finishSuccess(
                            title: "压缩包完好",
                            detail: "“\(archive.lastPathComponent)”通过完整性测试。",
                            revealTitle: "在 Finder 中显示"
                        )
                        job.onReveal = { NSWorkspace.shared.activateFileViewerSelecting([archive]) }
                    }
                } catch {
                    DispatchQueue.main.async {
                        if let archiveError = error as? ArchiveEngineError,
                           case .passwordRequired = archiveError {
                            if let entered = PasswordPrompt.ask(
                                title: "“\(archive.lastPathComponent)”需要密码",
                                message: "请输入密码后重新测试。"
                            ) {
                                run(with: entered)
                            } else {
                                job.finishFailure(title: "已取消", detail: "没有完成测试。")
                            }
                        } else if let archiveError = error as? ArchiveEngineError,
                                  case .cancelled = archiveError {
                            job.finishFailure(title: "已取消", detail: "没有完成测试。")
                        } else {
                            job.finishFailure(
                                title: "测试失败",
                                detail: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                            )
                        }
                    }
                }
            }
        }
        run(with: password)
    }

    // MARK: - Compression

    func compress(
        sources: [URL],
        destination: URL,
        format: ArchiveFormat,
        level: Int,
        password: String?,
        legacyWindowsZip: Bool = false
    ) {
        guard !sources.isEmpty else { return }
        let job = makeJob(title: "正在创建压缩包")
        jobs.append(job)
        job.onClose = { [weak self] in self?.remove(job) }
        job.onCancel = { [weak self] in self?.engine.cancel() }
        job.update(
            title: "正在压缩 \(sources.count) 个项目",
            detail: destination.lastPathComponent,
            progress: 0
        )
        job.present()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                _ = try self.engine.compress(
                    sources: sources,
                    destination: destination,
                    format: format,
                    level: level,
                    password: password,
                    progress: { value in
                        guard let value else { return }
                        DispatchQueue.main.async {
                            job.update(
                                title: "正在压缩 \(sources.count) 个项目",
                                detail: destination.lastPathComponent,
                                progress: value
                            )
                        }
                    }
                )
                DispatchQueue.main.async {
                    self.presentSuccess(
                        job: job,
                        title: "压缩完成",
                        detail: destination.path,
                        revealURL: destination,
                        style: AppSettings.compressionSuccessStyle
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    if let archiveError = error as? ArchiveEngineError,
                       case .cancelled = archiveError {
                        job.finishFailure(title: "已取消", detail: "没有完成压缩。")
                    } else {
                        job.finishFailure(
                            title: "压缩失败",
                            detail: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        )
                    }
                }
            }
        }
    }

    // MARK: - Command helpers

    func compressFromCommand(_ command: ArchiveCommand, parentWindow: NSWindow?) {
        let sources = command.paths.map { URL(fileURLWithPath: $0) }.filter {
            FileManager.default.fileExists(atPath: $0.path)
        }
        guard !sources.isEmpty else {
            Alert.show(title: "无法压缩", message: "选中的文件已经不存在。", window: parentWindow)
            return
        }

        let format = ArchiveFormat(rawValue: command.format ?? "") ?? .zip
        let level = command.compressionLevel ?? 5
        let base = archiveBaseName(for: sources)
        let mode = command.destinationMode ?? .sameFolder
        let custom = command.destination.map { URL(fileURLWithPath: $0, isDirectory: true) }

        let destinationDirectory: URL?
        switch mode {
        case .choose:
            destinationDirectory = chooseDirectory(
                title: "选择压缩包保存位置",
                message: "将创建“\(base).\(format.creationExtension)”。",
                parentWindow: parentWindow
            )
        case .custom:
            destinationDirectory = custom
        default:
            destinationDirectory = DirectoryResolver.directory(
                for: mode,
                archive: sources[0],
                custom: custom
            )
        }

        guard let destinationDirectory else { return }
        let output = FileName.archiveOutputURL(in: destinationDirectory, base: base, format: format)

        let formatForLegacy = ArchiveFormat(rawValue: command.format ?? "") ?? .zip
        let legacyWindowsZip = formatForLegacy == .zip && AppSettings.defaultLegacyWindowsZip
        if AppSettings.checkWindowsNames && !legacyWindowsZip {
            let issues = WindowsZip.scan(sources)
            if !issues.isEmpty {
                let alert = NSAlert()
                alert.messageText = "发现 Windows 不兼容文件名"
                alert.informativeText = """
                检测到 \(issues.count) 个文件名可能无法在 Windows 上正常解压，例如：
                \(issues.prefix(8).joined(separator: "\n"))

                建议在压缩选项中启用“兼容旧版 Windows 自带解压”，或先重命名这些文件。
                """
                alert.alertStyle = .warning
                alert.addButton(withTitle: "仍要创建")
                alert.addButton(withTitle: "取消")
                if alert.runModal() != .alertFirstButtonReturn { return }
            }
        }

        var password = command.password
        if password == nil && command.origin == "askPassword" {
            guard let entered = PasswordPrompt.ask(
                title: "设置 7Z 压缩密码",
                message: "密码用于加密压缩包内容并隐藏文件名。留空表示不加密。"
            ) else { return }
            password = entered
        }
        compress(
            sources: sources,
            destination: output,
            format: format,
            level: level,
            password: password,
            legacyWindowsZip: legacyWindowsZip
        )
    }

    private func archiveBaseName(for sources: [URL]) -> String {
        guard let first = sources.first else { return "归档" }
        if sources.count == 1 {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: first.path, isDirectory: &isDirectory)
            let name = first.lastPathComponent
            if isDirectory.boolValue { return name }
            let base = (name as NSString).deletingPathExtension
            return base.isEmpty ? name : base
        }
        return "归档"
    }

    // MARK: - Utilities

    private func makeJob(title: String) -> JobWindowController {
        let job = JobWindowController(title: title)
        return job
    }

    private func remove(_ job: JobWindowController) {
        jobs.removeAll { $0 === job }
    }

    private func jobDetail(for archives: [URL]) -> String {
        if archives.count == 1 {
            return archives[0].lastPathComponent
        }
        return "共 \(archives.count) 个压缩包"
    }

    private func chooseDirectory(title: String, message: String, parentWindow: NSWindow?) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "选择"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)

        if let parentWindow, parentWindow.isVisible {
            return panel.runModal() == .OK ? panel.url : nil
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
