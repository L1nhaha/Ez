import AppKit
import Foundation

enum CommandAction: String, Codable {
    case preview
    case extract
    case test
    case compress
    case newArchive
}

/// A small, serializable request passed from the Finder Sync extension to the app.
/// The JSON is written with 0600 permissions and consumed/deleted by the app.
struct ArchiveCommand: Codable {
    var action: CommandAction
    var paths: [String] = []
    var destinationMode: DestinationMode?
    var destination: String?
    var entries: [String]?
    var password: String?
    var deleteSource: Bool = false
    var format: String?
    var compressionLevel: Int?
    var origin: String?

    enum CodingKeys: String, CodingKey {
        case action
        case paths
        case destinationMode
        case destination
        case entries
        case password
        case deleteSource
        case format
        case compressionLevel
        case origin
    }

    init(action: CommandAction, paths: [String] = []) {
        self.action = action
        self.paths = paths
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        action = try container.decode(CommandAction.self, forKey: .action)
        paths = try container.decodeIfPresent([String].self, forKey: .paths) ?? []
        destinationMode = try container.decodeIfPresent(DestinationMode.self, forKey: .destinationMode)
        destination = try container.decodeIfPresent(String.self, forKey: .destination)
        entries = try container.decodeIfPresent([String].self, forKey: .entries)
        password = try container.decodeIfPresent(String.self, forKey: .password)
        deleteSource = try container.decodeIfPresent(Bool.self, forKey: .deleteSource) ?? false
        format = try container.decodeIfPresent(String.self, forKey: .format)
        compressionLevel = try container.decodeIfPresent(Int.self, forKey: .compressionLevel)
        origin = try container.decodeIfPresent(String.self, forKey: .origin)
    }
}

enum CommandBridgeError: LocalizedError {
    case invalidCommand
    case unableToLaunchApp
    case unableToPrepareCommand

    var errorDescription: String? {
        switch self {
        case .invalidCommand: return "命令格式无效。"
        case .unableToLaunchApp: return "无法启动 ArchiveX。"
        case .unableToPrepareCommand: return "无法准备跨进程命令。"
        }
    }
}

enum CommandBridge {
    static let scheme = "archivex"
    static let bundleIdentifier = "com.archivex.app"
    static let finderBundleIdentifier = "com.archivex.app.finder"

    private static let commandPasteboardPrefix = "com.archivex.command."
    private static let commandPasteboardType = NSPasteboard.PasteboardType("com.archivex.command.json")
    private static let maximumInlinePayloadLength = 6000

    static func isCommandURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == scheme else { return false }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let host = components.host?.lowercased() ?? components.path.lowercased()
        return host == "command" || host == "/command"
    }

    static func command(from url: URL) throws -> ArchiveCommand {
        guard isCommandURL(url) else { throw CommandBridgeError.invalidCommand }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw CommandBridgeError.invalidCommand
        }
        let items = components.queryItems ?? []

        if let payload = items.first(where: { $0.name == "payload" })?.value {
            guard let data = Data(base64URLEncoded: payload) else {
                throw CommandBridgeError.invalidCommand
            }
            do {
                return try JSONDecoder().decode(ArchiveCommand.self, from: data)
            } catch {
                throw CommandBridgeError.invalidCommand
            }
        }

        if let token = items.first(where: { $0.name == "pasteboard" })?.value {
            guard let data = takePasteboardCommand(token: token) else {
                throw CommandBridgeError.invalidCommand
            }
            do {
                return try JSONDecoder().decode(ArchiveCommand.self, from: data)
            } catch {
                throw CommandBridgeError.invalidCommand
            }
        }

        throw CommandBridgeError.invalidCommand
    }

    /// Sends a command to the containing application without touching the
    /// Finder extension's sandbox container. Reading another app's container
    /// triggers the macOS "access data from other apps" privacy prompt.
    static func dispatch(_ command: ArchiveCommand) throws {
        let url = try commandURL(for: command)

        if let appURL = containingAppURL() {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.addsToRecentItems = false
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
                if let error {
                    NSLog("ArchiveX: unable to open command URL: \(error.localizedDescription)")
                }
            }
        } else {
            guard NSWorkspace.shared.open(url) else {
                throw CommandBridgeError.unableToLaunchApp
            }
        }
    }

    static func containingAppURL() -> URL? {
        var url = Bundle.main.bundleURL
        while url.path != "/" {
            if url.pathExtension.lowercased() == "app" {
                return url
            }
            url.deleteLastPathComponent()
        }
        return nil
    }

    private static func commandURL(for command: ArchiveCommand) throws -> URL {
        let data: Data
        do {
            data = try JSONEncoder().encode(command)
        } catch {
            throw CommandBridgeError.unableToPrepareCommand
        }

        var components = URLComponents()
        components.scheme = scheme
        components.host = "command"

        let payload = data.base64URLEncodedString
        if payload.count <= maximumInlinePayloadLength {
            components.queryItems = [URLQueryItem(name: "payload", value: payload)]
        } else {
            let token = UUID().uuidString
            let pasteboard = NSPasteboard(name: NSPasteboard.Name(commandPasteboardPrefix + token))
            pasteboard.clearContents()
            guard pasteboard.setData(data, forType: commandPasteboardType) else {
                throw CommandBridgeError.unableToPrepareCommand
            }
            components.queryItems = [URLQueryItem(name: "pasteboard", value: token)]
        }

        guard let url = components.url else {
            throw CommandBridgeError.unableToPrepareCommand
        }
        return url
    }

    private static func takePasteboardCommand(token: String) -> Data? {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(commandPasteboardPrefix + token))
        defer { pasteboard.clearContents() }
        return pasteboard.data(forType: commandPasteboardType)
    }
}

private extension Data {
    var base64URLEncodedString: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URLEncoded string: String) {
        var value = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = value.count % 4
        if remainder > 0 {
            value += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: value) else { return nil }
        self = data
    }
}
