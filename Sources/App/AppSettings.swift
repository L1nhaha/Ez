import Foundation

enum SuccessNotificationStyle: String, CaseIterable {
    case none
    case inApp
    case system

    var displayName: String {
        switch self {
        case .none: return "不提示"
        case .inApp: return "应用内提示"
        case .system: return "系统通知"
        }
    }
}

enum ArchiveDoubleClickAction: String, CaseIterable {
    case systemDefault
    case openPreview

    var displayName: String {
        switch self {
        case .systemDefault: return "使用系统默认（直接解压）"
        case .openPreview: return "在 Ez易压中打开预览"
        }
    }
}

enum ArchiveOpenMode: String, CaseIterable {
    case tab
    case window

    var displayName: String {
        switch self {
        case .tab: return "新建标签页"
        case .window: return "新建独立窗口"
        }
    }
}

enum AppSettings {
    enum Key {
        static let excludeMacMetadata = "excludeMacMetadata"
        static let defaultCompressionFormat = "defaultCompressionFormat"
        static let defaultCompressionLevel = "defaultCompressionLevel"
        static let defaultExtractionMode = "defaultExtractionMode"
        static let autoRevealResults = "autoRevealResults"
        static let extractionSuccessStyle = "extractionSuccessStyle"
        static let compressionSuccessStyle = "compressionSuccessStyle"
        static let finderWelcomePromptDismissed = "finderWelcomePromptDismissed"
        static let defaultLegacyWindowsZip = "defaultLegacyWindowsZip"
        static let checkWindowsNames = "checkWindowsNames"
        static let archiveDoubleClickAction = "archiveDoubleClickAction"
        static let archiveOpenMode = "archiveOpenMode"
        static let previousArchiveDefaultHandlers = "previousArchiveDefaultHandlers"
    }

    static let didChange = Notification.Name("com.ez.settingsDidChange")
    private static let defaults = UserDefaults.standard

    static func registerDefaults() {
        defaults.register(defaults: [
            Key.excludeMacMetadata: true,
            Key.defaultCompressionFormat: ArchiveFormat.zip.rawValue,
            Key.defaultCompressionLevel: 5,
            Key.defaultExtractionMode: DestinationMode.choose.rawValue,
            Key.autoRevealResults: false,
            Key.extractionSuccessStyle: SuccessNotificationStyle.inApp.rawValue,
            Key.compressionSuccessStyle: SuccessNotificationStyle.inApp.rawValue,
            Key.finderWelcomePromptDismissed: false,
            Key.defaultLegacyWindowsZip: false,
            Key.checkWindowsNames: true,
            Key.archiveDoubleClickAction: ArchiveDoubleClickAction.systemDefault.rawValue,
            Key.archiveOpenMode: ArchiveOpenMode.tab.rawValue
        ])
    }

    static var excludeMacMetadata: Bool {
        get { defaults.bool(forKey: Key.excludeMacMetadata) }
        set {
            defaults.set(newValue, forKey: Key.excludeMacMetadata)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var defaultCompressionFormat: ArchiveFormat {
        get {
            let raw = defaults.string(forKey: Key.defaultCompressionFormat) ?? ArchiveFormat.zip.rawValue
            return ArchiveFormat(rawValue: raw) ?? .zip
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.defaultCompressionFormat)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var defaultCompressionLevel: Int {
        get {
            let value = defaults.integer(forKey: Key.defaultCompressionLevel)
            return [0, 1, 5, 7, 9].contains(value) ? value : 5
        }
        set {
            defaults.set(newValue, forKey: Key.defaultCompressionLevel)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var defaultExtractionMode: DestinationMode {
        get {
            let raw = defaults.string(forKey: Key.defaultExtractionMode) ?? DestinationMode.choose.rawValue
            switch DestinationMode(rawValue: raw) ?? .choose {
            case .sameFolder, .desktop, .downloads, .choose:
                return DestinationMode(rawValue: raw) ?? .choose
            default:
                return .choose
            }
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.defaultExtractionMode)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var autoRevealResults: Bool {
        get { defaults.bool(forKey: Key.autoRevealResults) }
        set {
            defaults.set(newValue, forKey: Key.autoRevealResults)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var finderWelcomePromptDismissed: Bool {
        get { defaults.bool(forKey: Key.finderWelcomePromptDismissed) }
        set {
            defaults.set(newValue, forKey: Key.finderWelcomePromptDismissed)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var defaultLegacyWindowsZip: Bool {
        get { defaults.bool(forKey: Key.defaultLegacyWindowsZip) }
        set {
            defaults.set(newValue, forKey: Key.defaultLegacyWindowsZip)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var checkWindowsNames: Bool {
        get {
            if defaults.object(forKey: Key.checkWindowsNames) == nil { return true }
            return defaults.bool(forKey: Key.checkWindowsNames)
        }
        set {
            defaults.set(newValue, forKey: Key.checkWindowsNames)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var archiveDoubleClickAction: ArchiveDoubleClickAction {
        get {
            let raw = defaults.string(forKey: Key.archiveDoubleClickAction)
                ?? ArchiveDoubleClickAction.systemDefault.rawValue
            return ArchiveDoubleClickAction(rawValue: raw) ?? .systemDefault
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.archiveDoubleClickAction)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var archiveOpenMode: ArchiveOpenMode {
        get {
            let raw = defaults.string(forKey: Key.archiveOpenMode) ?? ArchiveOpenMode.tab.rawValue
            return ArchiveOpenMode(rawValue: raw) ?? .tab
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.archiveOpenMode)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    /// Default handlers that were active before Ez took over archive
    /// types, keyed by UTType identifier. Stored as application paths.
    static var previousArchiveDefaultHandlers: [String: String] {
        get { defaults.dictionary(forKey: Key.previousArchiveDefaultHandlers) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.previousArchiveDefaultHandlers) }
    }

    static var extractionSuccessStyle: SuccessNotificationStyle {
        get {
            let raw = defaults.string(forKey: Key.extractionSuccessStyle) ?? SuccessNotificationStyle.inApp.rawValue
            return SuccessNotificationStyle(rawValue: raw) ?? .inApp
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.extractionSuccessStyle)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var compressionSuccessStyle: SuccessNotificationStyle {
        get {
            let raw = defaults.string(forKey: Key.compressionSuccessStyle) ?? SuccessNotificationStyle.inApp.rawValue
            return SuccessNotificationStyle(rawValue: raw) ?? .inApp
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.compressionSuccessStyle)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static func reset() {
        defaults.set(true, forKey: Key.excludeMacMetadata)
        defaults.set(ArchiveFormat.zip.rawValue, forKey: Key.defaultCompressionFormat)
        defaults.set(5, forKey: Key.defaultCompressionLevel)
        defaults.set(DestinationMode.choose.rawValue, forKey: Key.defaultExtractionMode)
        defaults.set(false, forKey: Key.autoRevealResults)
        defaults.set(SuccessNotificationStyle.inApp.rawValue, forKey: Key.extractionSuccessStyle)
        defaults.set(SuccessNotificationStyle.inApp.rawValue, forKey: Key.compressionSuccessStyle)
        defaults.set(false, forKey: Key.finderWelcomePromptDismissed)
        defaults.set(false, forKey: Key.defaultLegacyWindowsZip)
        defaults.set(true, forKey: Key.checkWindowsNames)
        defaults.set(ArchiveDoubleClickAction.systemDefault.rawValue, forKey: Key.archiveDoubleClickAction)
        defaults.set(ArchiveOpenMode.tab.rawValue, forKey: Key.archiveOpenMode)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}
