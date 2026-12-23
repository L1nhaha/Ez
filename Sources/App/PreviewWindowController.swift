import AppKit
import QuickLookUI

final class PreviewWindowController: NSWindowController, NSWindowDelegate {
    private static var activeControllers: [PreviewWindowController] = []

    private var workDirectory: URL?
    private var fileURL: URL?
    private let previewView = QLPreviewView(frame: .zero, style: .normal)!

    static func show(fileURL: URL, displayName: String, workDirectory: URL, parentWindow: NSWindow?) {
        let controller = PreviewWindowController(fileURL: fileURL, displayName: displayName, workDirectory: workDirectory)
        activeControllers.append(controller)
        controller.showWindow(nil)
        if let parentWindow {
            controller.window?.setFrameOrigin(
                NSPoint(
                    x: parentWindow.frame.midX - (controller.window?.frame.width ?? 760) / 2,
                    y: parentWindow.frame.midY - (controller.window?.frame.height ?? 620) / 2
                )
            )
        }
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(fileURL: URL, displayName: String, workDirectory: URL) {
        self.fileURL = fileURL
        self.workDirectory = workDirectory

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 640),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = displayName
        window.subtitle = "Ez易压 快速预览"
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 520, height: 420)
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildContent() {
        guard let window, let fileURL else { return }
        let container = NSView()
        window.contentView = container

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(header)

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = NSWorkspace.shared.icon(forFile: fileURL.path)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: fileURL.lastPathComponent)
        name.translatesAutoresizingMaskIntoConstraints = false
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingMiddle
        let detail = NSTextField(labelWithString: "临时解压的预览副本，关闭窗口后自动清理")
        detail.translatesAutoresizingMaskIntoConstraints = false
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor

        let openButton = NSButton(title: "用默认应用打开", target: self, action: #selector(openExternally))
        openButton.translatesAutoresizingMaskIntoConstraints = false
        openButton.bezelStyle = .rounded
        openButton.controlSize = .small

        header.addSubview(icon)
        header.addSubview(name)
        header.addSubview(detail)
        header.addSubview(openButton)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 52),
            icon.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            name.topAnchor.constraint(equalTo: header.topAnchor, constant: 10),
            name.trailingAnchor.constraint(lessThanOrEqualTo: openButton.leadingAnchor, constant: -12),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 2),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: openButton.leadingAnchor, constant: -12),
            openButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            openButton.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])

        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.autostarts = true
        previewView.previewItem = fileURL as NSURL
        container.addSubview(previewView)
        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: header.bottomAnchor),
            previewView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    @objc private func openExternally() {
        guard let fileURL else { return }
        NSWorkspace.shared.open(fileURL)
    }

    func windowWillClose(_ notification: Notification) {
        if let workDirectory {
            try? FileManager.default.removeItem(at: workDirectory)
        }
        workDirectory = nil
        PreviewWindowController.activeControllers.removeAll { $0 === self }
    }
}
