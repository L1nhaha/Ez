import AppKit
import UniformTypeIdentifiers

/// Changes the macOS default application for archive types so that
/// double-clicking an archive can open the ArchiveX preview window.
enum ArchiveDefaultHandler {
    struct Target {
        let type: UTType
        let extensions: [String]

        var label: String {
            extensions.map { $0.uppercased() }.joined(separator: "/")
        }
    }

    struct Result {
        var changed: [String] = []
        var skipped: [String] = []
        var failures: [String] = []
    }

    /// Formats with dedicated system handlers. Changing these would replace
    /// disk-image mounting, Java launching or the Books reader, which is not
    /// what "double-click an archive" should do.
    private static let excludedExtensions: Set<String> = ["iso", "dmg", "epub", "jar"]

    private static let fallbackExtensions = [
        "zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2",
        "xz", "txz", "zst", "tzst", "lzma", "cab", "cpio", "war", "apk", "xpi"
    ]

    private static let archiveUtilityIdentifier = "com.apple.archiveutility"

    /// Archive types declared in Info.plist, grouped by UTI so that e.g.
    /// TBZ and TBZ2 only require one default-handler change.
    static let targets: [Target] = {
        let documentTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        var extensions = documentTypes.flatMap { $0["CFBundleTypeExtensions"] as? [String] ?? [] }
        if extensions.isEmpty {
            extensions = fallbackExtensions
        }

        var order: [String] = []
        var types: [String: UTType] = [:]
        var extensionsByType: [String: [String]] = [:]
        for extensionName in extensions {
            let lower = extensionName.lowercased()
            guard !excludedExtensions.contains(lower),
                  let type = UTType(filenameExtension: lower) else { continue }
            if types[type.identifier] == nil {
                types[type.identifier] = type
                order.append(type.identifier)
            }
            extensionsByType[type.identifier, default: []].append(lower)
        }

        return order.compactMap { identifier in
            guard let type = types[identifier] else { return nil }
            return Target(type: type, extensions: extensionsByType[identifier] ?? [])
        }
    }()

    static var primaryTarget: Target? {
        targets.first { $0.extensions.contains("zip") } ?? targets.first
    }

    private static var applicationURL: URL {
        Bundle.main.bundleURL
    }

    private static var applicationIdentifier: String? {
        Bundle.main.bundleIdentifier
    }

    // MARK: - Queries

    static func currentDefaultApplication(for type: UTType) -> URL? {
        NSWorkspace.shared.urlForApplication(toOpen: type)
    }

    static func isArchiveX(_ url: URL?) -> Bool {
        guard let url else { return false }
        if let identifier = Bundle(url: url)?.bundleIdentifier,
           identifier == applicationIdentifier {
            return true
        }
        return url.standardizedFileURL.path == applicationURL.standardizedFileURL.path
    }

    static func isArchiveXDefault(for type: UTType) -> Bool {
        isArchiveX(currentDefaultApplication(for: type))
    }

    static func displayName(for url: URL) -> String {
        if isArchiveX(url) { return "ArchiveX" }
        var localized = FileManager.default.displayName(atPath: url.path)
        if localized.hasSuffix(".app") {
            localized = String(localized.dropLast(4))
        }
        if !localized.isEmpty { return localized }
        if let name = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String {
            return name
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func currentDefaultName(for type: UTType) -> String {
        guard let url = currentDefaultApplication(for: type) else { return "无" }
        return displayName(for: url)
    }

    static func statusLines() -> [String] {
        targets.map { target in
            let name = currentDefaultName(for: target.type)
            return "\(target.label)\t\(target.type.identifier)\t\(name)"
        }
    }

    // MARK: - Changes

    /// Make ArchiveX the default handler for archive types. The previous
    /// handlers are remembered so the change can be undone later.
    static func applyPreviewDefault(completion: @escaping (Result) -> Void) {
        let appURL = applicationURL
        let targets = self.targets
        var previous = AppSettings.previousArchiveDefaultHandlers
        var result = Result()
        var index = 0

        func finish() {
            AppSettings.previousArchiveDefaultHandlers = previous
            completion(result)
        }

        func step() {
            guard index < targets.count else {
                finish()
                return
            }
            let target = targets[index]
            index += 1

            let current = currentDefaultApplication(for: target.type)
            if isArchiveX(current) {
                result.skipped.append(target.label)
                step()
                return
            }

            let previousPath = current?.path ?? ""
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: target.type) { error in
                DispatchQueue.main.async {
                    if let error {
                        result.failures.append("\(target.label)：\(error.localizedDescription)")
                    } else {
                        result.changed.append(target.label)
                        previous[target.type.identifier] = previousPath
                    }
                    step()
                }
            }
        }

        step()
    }

    /// Restore the default handlers that were active before ArchiveX took
    /// over. Formats that never had another handler (e.g. RAR on a clean Mac)
    /// are left with ArchiveX.
    static func restoreSystemDefault(completion: @escaping (Result) -> Void) {
        let targets = self.targets
        var previous = AppSettings.previousArchiveDefaultHandlers
        var result = Result()
        var index = 0

        func finish() {
            AppSettings.previousArchiveDefaultHandlers = previous
            completion(result)
        }

        func step() {
            guard index < targets.count else {
                finish()
                return
            }
            let target = targets[index]
            index += 1

            guard isArchiveX(currentDefaultApplication(for: target.type)) else {
                previous.removeValue(forKey: target.type.identifier)
                result.skipped.append(target.label)
                step()
                return
            }

            // Only undo types that this setting actually changed. Types that
            // were already handled by ArchiveX before (for example RAR on a
            // clean Mac) must stay untouched.
            guard let savedPath = previous[target.type.identifier] else {
                result.skipped.append(target.label)
                step()
                return
            }

            var destination: URL?
            if !savedPath.isEmpty {
                let savedURL = URL(fileURLWithPath: savedPath)
                if FileManager.default.fileExists(atPath: savedURL.path), !isArchiveX(savedURL) {
                    destination = savedURL
                }
            }
            if destination == nil {
                let candidates = NSWorkspace.shared.urlsForApplications(toOpen: target.type)
                destination = candidates.first {
                    Bundle(url: $0)?.bundleIdentifier == archiveUtilityIdentifier
                }
            }

            guard let destination else {
                // No restorable system handler for this format. Leave ArchiveX
                // in place rather than pointing the type at an unrelated app.
                previous.removeValue(forKey: target.type.identifier)
                result.skipped.append(target.label)
                step()
                return
            }

            NSWorkspace.shared.setDefaultApplication(at: destination, toOpen: target.type) { error in
                DispatchQueue.main.async {
                    if let error {
                        result.failures.append("\(target.label)：\(error.localizedDescription)")
                    } else {
                        result.changed.append(target.label)
                        previous.removeValue(forKey: target.type.identifier)
                    }
                    step()
                }
            }
        }

        step()
    }
}
