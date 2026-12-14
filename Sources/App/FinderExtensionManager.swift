import AppKit
import FinderSync

enum FinderExtensionManager {
    static let statusDidChange = Notification.Name("com.archivex.finderStatusDidChange")

    static var isEnabled: Bool {
        FIFinderSyncController.isExtensionEnabled
    }

    static var appexURL: URL? {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("PlugIns", isDirectory: true)
            .appendingPathComponent("ArchiveXFinder.appex", isDirectory: true)
    }

    static func enable(presentingWindow: NSWindow?) {
        if isEnabled {
            Alert.show(
                title: "Finder 右键菜单已启用",
                message: "在 Finder 中选择文件后右键，就能看到 ArchiveX 的“解压到”和“压缩为”菜单。",
                style: .informational,
                window: presentingWindow
            )
            return
        }

        if let appexURL, FileManager.default.fileExists(atPath: appexURL.path) {
            runPluginkit(["-a", appexURL.path])
            runPluginkit(["-e", "use", "-i", CommandBridge.finderBundleIdentifier])
            notifyStatusChanged(after: 0.8)
        }

        let alert = NSAlert()
        alert.messageText = "启用 Finder 右键菜单"
        alert.informativeText = """
        ArchiveX 已尝试注册 Finder 扩展。

        如果 Finder 中还没有出现菜单，请打开：
        系统设置 → 通用 → 登录项与扩展 → Finder 扩展，然后勾选 ArchiveX。

        启用后无需打开 ArchiveX，即可在 Finder 右键菜单中直接预览、解压或压缩。
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        let response: NSApplication.ModalResponse
        if let presentingWindow, presentingWindow.isVisible {
            response = alert.runModal()
        } else {
            response = alert.runModal()
        }
        if response == .alertFirstButtonReturn {
            openExtensionsSettings()
        }
    }

    static func repair(presentingWindow: NSWindow?) {
        guard let appexURL, FileManager.default.fileExists(atPath: appexURL.path) else {
            Alert.show(
                title: "找不到 Finder 扩展",
                message: "当前应用包中缺少 ArchiveXFinder.appex，请重新安装 ArchiveX。",
                window: presentingWindow
            )
            return
        }

        runPluginkit(["-a", appexURL.path])
        runPluginkit(["-e", "use", "-i", CommandBridge.finderBundleIdentifier])
        terminateExtensionProcesses(appexPath: appexURL.path)
        notifyStatusChanged(after: 0.8)

        let alert = NSAlert()
        alert.messageText = "Finder 集成已重新注册"
        alert.informativeText = """
        如果右键菜单仍未出现，请重启 Finder 以强制加载扩展。
        重启 Finder 会暂时关闭所有 Finder 窗口，之后会自动重新打开。
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "重启 Finder")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            restartFinder()
        }
    }

    static func restartFinder() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
            notifyStatusChanged(after: 0.8)
        }
    }

    static func notifyStatusChanged(after delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            NotificationCenter.default.post(name: statusDidChange, object: nil)
        }
    }

    private static func terminateExtensionProcesses(appexPath: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        process.arguments = ["-f", appexPath]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    static func openExtensionsSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.FinderSync"
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private static func runPluginkit(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
