import AppKit
import FinderSync

final class WelcomeViewController: NSViewController {
    var onOpenArchive: (() -> Void)?
    var onNewArchive: (() -> Void)?
    var onEnableFinder: (() -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    private let dropView = DashedDropView()
    private let finderStatusView = NSView()
    private let finderStatusIcon = NSImageView()
    private let finderStatusTitle = NSTextField(labelWithString: "")
    private let finderStatusDetail = NSTextField(labelWithString: "")
    private let finderStatusButton = NSButton()
    private let dismissFinderButton = NSButton()
    private var finderStatusTopConstraint: NSLayoutConstraint?
    private var finderStatusHeightConstraint: NSLayoutConstraint?

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(container)

        NSLayoutConstraint.activate([
            container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            container.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            container.widthAnchor.constraint(lessThanOrEqualToConstant: 700),
            container.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 44),
            container.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -44)
        ])

        dropView.translatesAutoresizingMaskIntoConstraints = false
        dropView.onDrop = { [weak self] urls in
            self?.onDropFiles?(urls)
        }
        container.addSubview(dropView)
        NSLayoutConstraint.activate([
            dropView.topAnchor.constraint(equalTo: container.topAnchor),
            dropView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dropView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            dropView.widthAnchor.constraint(greaterThanOrEqualToConstant: 560),
            dropView.heightAnchor.constraint(equalToConstant: 360)
        ])

        let icon = NSImageView()
        icon.image = UI.symbol("archivebox.fill", size: 58, weight: .regular)
        icon.contentTintColor = .controlAccentColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 72).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let title = UI.label(
            "预览压缩包，只解压需要的部分",
            font: .systemFont(ofSize: 25, weight: .semibold),
            alignment: .center
        )
        title.maximumNumberOfLines = 2
        let subtitle = UI.label(
            "把压缩包拖到这里，或从 Finder 右键菜单直接解压、压缩和预览",
            font: .systemFont(ofSize: 14),
            color: .secondaryLabelColor,
            alignment: .center,
            maximumLines: 2
        )
        subtitle.preferredMaxLayoutWidth = 500

        let openButton = NSButton(title: "打开压缩包…", target: self, action: #selector(openTapped))
        openButton.bezelStyle = .rounded
        openButton.controlSize = .large
        openButton.keyEquivalent = "\r"

        let newButton = NSButton(title: "新建压缩包…", target: self, action: #selector(newTapped))
        newButton.bezelStyle = .rounded
        newButton.controlSize = .large

        let buttonStack = NSStackView(views: [openButton, newButton])
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 10
        buttonStack.alignment = .centerY

        let contentStack = NSStackView(views: [icon, title, subtitle, buttonStack])
        contentStack.orientation = .vertical
        contentStack.alignment = .centerX
        contentStack.spacing = 13
        contentStack.setCustomSpacing(18, after: subtitle)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        dropView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.centerXAnchor.constraint(equalTo: dropView.centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: dropView.centerYAnchor, constant: 2),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: dropView.leadingAnchor, constant: 30),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: dropView.trailingAnchor, constant: -30)
        ])

        finderStatusView.translatesAutoresizingMaskIntoConstraints = false
        finderStatusView.wantsLayer = true
        finderStatusView.layer?.cornerRadius = 10
        finderStatusView.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        container.addSubview(finderStatusView)
        let finderTop = finderStatusView.topAnchor.constraint(equalTo: dropView.bottomAnchor, constant: 16)
        let finderHeight = finderStatusView.heightAnchor.constraint(equalToConstant: 58)
        finderStatusTopConstraint = finderTop
        finderStatusHeightConstraint = finderHeight
        NSLayoutConstraint.activate([
            finderTop,
            finderStatusView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            finderStatusView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            finderHeight,
            finderStatusView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        finderStatusIcon.translatesAutoresizingMaskIntoConstraints = false
        finderStatusIcon.imageScaling = .scaleProportionallyUpOrDown
        finderStatusTitle.translatesAutoresizingMaskIntoConstraints = false
        finderStatusTitle.font = .systemFont(ofSize: 13, weight: .medium)
        finderStatusDetail.translatesAutoresizingMaskIntoConstraints = false
        finderStatusDetail.font = .systemFont(ofSize: 11.5)
        finderStatusDetail.textColor = .secondaryLabelColor

        finderStatusButton.translatesAutoresizingMaskIntoConstraints = false
        finderStatusButton.bezelStyle = .rounded
        finderStatusButton.controlSize = .small
        finderStatusButton.target = self
        finderStatusButton.action = #selector(enableFinderTapped)

        dismissFinderButton.translatesAutoresizingMaskIntoConstraints = false
        dismissFinderButton.title = "不再提示"
        dismissFinderButton.bezelStyle = .inline
        dismissFinderButton.controlSize = .small
        dismissFinderButton.font = .systemFont(ofSize: 11.5)
        dismissFinderButton.target = self
        dismissFinderButton.action = #selector(dismissFinderTapped)

        let finderButtons = NSStackView(views: [finderStatusButton, dismissFinderButton])
        finderButtons.orientation = .horizontal
        finderButtons.spacing = 8
        finderButtons.alignment = .centerY
        finderButtons.translatesAutoresizingMaskIntoConstraints = false

        finderStatusView.addSubview(finderStatusIcon)
        finderStatusView.addSubview(finderStatusTitle)
        finderStatusView.addSubview(finderStatusDetail)
        finderStatusView.addSubview(finderButtons)

        NSLayoutConstraint.activate([
            finderStatusIcon.leadingAnchor.constraint(equalTo: finderStatusView.leadingAnchor, constant: 16),
            finderStatusIcon.centerYAnchor.constraint(equalTo: finderStatusView.centerYAnchor),
            finderStatusIcon.widthAnchor.constraint(equalToConstant: 22),
            finderStatusIcon.heightAnchor.constraint(equalToConstant: 22),
            finderStatusTitle.leadingAnchor.constraint(equalTo: finderStatusIcon.trailingAnchor, constant: 10),
            finderStatusTitle.topAnchor.constraint(equalTo: finderStatusView.topAnchor, constant: 11),
            finderStatusTitle.trailingAnchor.constraint(lessThanOrEqualTo: finderButtons.leadingAnchor, constant: -12),
            finderStatusDetail.leadingAnchor.constraint(equalTo: finderStatusTitle.leadingAnchor),
            finderStatusDetail.topAnchor.constraint(equalTo: finderStatusTitle.bottomAnchor, constant: 1),
            finderStatusDetail.trailingAnchor.constraint(lessThanOrEqualTo: finderButtons.leadingAnchor, constant: -12),
            finderButtons.trailingAnchor.constraint(equalTo: finderStatusView.trailingAnchor, constant: -12),
            finderButtons.centerYAnchor.constraint(equalTo: finderStatusView.centerYAnchor)
        ])

        refreshFinderStatus()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appBecameActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsChanged),
            name: AppSettings.didChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsChanged),
            name: FinderExtensionManager.statusDidChange,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refreshFinderStatus()
    }

    @objc private func appBecameActive() {
        refreshFinderStatus()
    }

    @objc private func settingsChanged() {
        refreshFinderStatus()
    }

    func refreshFinderStatus() {
        let enabled = FIFinderSyncController.isExtensionEnabled
        let dismissed = AppSettings.finderWelcomePromptDismissed
        // Do not keep a "success" card around after the extension is enabled,
        // and honor the user's "don't show again" choice.
        let shouldShow = !enabled && !dismissed
        finderStatusView.isHidden = !shouldShow
        finderStatusTopConstraint?.constant = shouldShow ? 16 : 0
        finderStatusHeightConstraint?.constant = shouldShow ? 58 : 0

        guard shouldShow else { return }
        finderStatusIcon.image = UI.symbol("exclamationmark.triangle.fill", size: 20, weight: .medium)
        finderStatusIcon.contentTintColor = .systemOrange
        finderStatusTitle.stringValue = "启用 Finder 右键菜单"
        finderStatusDetail.stringValue = "启用后无需打开 ArchiveX，即可在 Finder 中直接预览或解压。"
        finderStatusButton.isHidden = false
        finderStatusButton.title = "去启用…"
        dismissFinderButton.isHidden = false
    }

    @objc private func openTapped() {
        onOpenArchive?()
    }

    @objc private func newTapped() {
        onNewArchive?()
    }

    @objc private func enableFinderTapped() {
        onEnableFinder?()
    }

    @objc private func dismissFinderTapped() {
        AppSettings.finderWelcomePromptDismissed = true
        refreshFinderStatus()
    }
}
