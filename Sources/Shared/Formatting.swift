import Foundation

enum Formatting {
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    static func bytes(_ value: Int64) -> String {
        if value <= 0 { return "—" }
        if value < 1024 { return "\(value) B" }
        return byteFormatter.string(fromByteCount: value)
    }

    static func date(_ value: Date?) -> String {
        guard let value else { return "—" }
        return dateFormatter.string(from: value)
    }

    static func ratio(total: Int64, packed: Int64) -> String {
        guard total > 0, packed > 0 else { return "—" }
        let value = min(100, max(0, Double(packed) / Double(total) * 100))
        return String(format: "%.0f%%", value)
    }

    static func itemCount(files: Int, folders: Int) -> String {
        var parts: [String] = []
        if files > 0 { parts.append("\(files) 个文件") }
        if folders > 0 { parts.append("\(folders) 个文件夹") }
        return parts.isEmpty ? "空压缩包" : parts.joined(separator: "，")
    }
}

enum FileName {
    /// Returns a URL that does not yet exist, using "名称 2", "名称 3" suffixes.
    static func uniqueURL(in directory: URL, preferredName: String, isDirectory: Bool = true) -> URL {
        let manager = FileManager.default
        var candidate = directory.appendingPathComponent(preferredName, isDirectory: isDirectory)
        guard manager.fileExists(atPath: candidate.path) else { return candidate }

        let ext = isDirectory ? "" : (preferredName as NSString).pathExtension
        let base = isDirectory ? preferredName : (preferredName as NSString).deletingPathExtension
        var index = 2
        repeat {
            let suffix = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            candidate = directory.appendingPathComponent(suffix, isDirectory: isDirectory)
            index += 1
        } while manager.fileExists(atPath: candidate.path)
        return candidate
    }

    static func archiveOutputURL(in directory: URL, base: String, format: ArchiveFormat) -> URL {
        let name = "\(base).\(format.creationExtension)"
        return uniqueURL(in: directory, preferredName: name, isDirectory: false)
    }

    static func commonParent(of urls: [URL]) -> URL {
        guard var parent = urls.first?.deletingLastPathComponent() else {
            return FileManager.default.homeDirectoryForCurrentUser
        }
        for url in urls.dropFirst() {
            let candidate = url.deletingLastPathComponent()
            while parent.path != "/" && !candidate.path.hasPrefix(parent.path + "/") && candidate.path != parent.path {
                parent.deleteLastPathComponent()
            }
            if parent.path == "/" { break }
        }
        return parent
    }
}

enum DirectoryResolver {
    static func directory(for mode: DestinationMode, archive: URL, custom: URL? = nil) -> URL? {
        switch mode {
        case .sameFolder:
            return archive.deletingLastPathComponent()
        case .desktop:
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        case .documents:
            return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        case .downloads:
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        case .custom:
            return custom
        case .choose:
            return nil
        }
    }
}


enum UserFolderName {
    static func displayName(for url: URL) -> String {
        let manager = FileManager.default
        let standard: [(FileManager.SearchPathDirectory, String)] = [
            (.desktopDirectory, "桌面"),
            (.documentDirectory, "文稿"),
            (.downloadsDirectory, "下载")
        ]
        for (directory, name) in standard {
            if let candidate = manager.urls(for: directory, in: .userDomainMask).first,
               candidate.standardizedFileURL == url.standardizedFileURL {
                return name
            }
        }
        return manager.displayName(atPath: url.path)
    }
}
