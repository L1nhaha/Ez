import Foundation

/// Formats that ArchiveX can browse and extract through the bundled 7-Zip engine.
enum ArchiveFormat: String, Codable, CaseIterable {
    case zip
    case sevenZip
    case rar
    case tar
    case tarGzip
    case tarBzip2
    case tarXz
    case gzip
    case bzip2
    case xz
    case zstd
    case lzma
    case cab
    case iso
    case cpio
    case dmg
    case other

    var displayName: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .rar: return "RAR"
        case .tar: return "TAR"
        case .tarGzip: return "TAR.GZ"
        case .tarBzip2: return "TAR.BZ2"
        case .tarXz: return "TAR.XZ"
        case .gzip: return "GZIP"
        case .bzip2: return "BZIP2"
        case .xz: return "XZ"
        case .zstd: return "ZSTD"
        case .lzma: return "LZMA"
        case .cab: return "CAB"
        case .iso: return "ISO"
        case .cpio: return "CPIO"
        case .dmg: return "DMG"
        case .other: return "压缩包"
        }
    }

    var canCreate: Bool {
        switch self {
        case .zip, .sevenZip, .tar, .tarGzip, .tarBzip2, .tarXz:
            return true
        default:
            return false
        }
    }

    var creationExtension: String {
        switch self {
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tar: return "tar"
        case .tarGzip: return "tar.gz"
        case .tarBzip2: return "tar.bz2"
        case .tarXz: return "tar.xz"
        default: return "zip"
        }
    }

    var isTarContainer: Bool {
        self == .tar || self == .tarGzip || self == .tarBzip2 || self == .tarXz
    }

    var isCompressedTar: Bool {
        self == .tarGzip || self == .tarBzip2 || self == .tarXz
    }

    var supportsPassword: Bool {
        self == .zip || self == .sevenZip
    }

    /// 7-Zip compression switch for the outer stream of a TAR archive.
    var tarCompressionType: String? {
        switch self {
        case .tarGzip: return "gzip"
        case .tarBzip2: return "bzip2"
        case .tarXz: return "xz"
        default: return nil
        }
    }

    /// Longest suffixes must be checked first.
    private static let suffixTable: [(String, ArchiveFormat)] = [
        (".tar.gz", .tarGzip),
        (".tar.bz2", .tarBzip2),
        (".tar.xz", .tarXz),
        (".tar.zst", .zstd),
        (".tar.lzma", .lzma),
        (".zipx", .zip),
        (".tgz", .tarGzip),
        (".tbz2", .tarBzip2),
        (".tbz", .tarBzip2),
        (".txz", .tarXz),
        (".tzst", .zstd),
        (".zip", .zip),
        (".7z", .sevenZip),
        (".rar", .rar),
        (".tar", .tar),
        (".gz", .gzip),
        (".bz2", .bzip2),
        (".xz", .xz),
        (".zst", .zstd),
        (".lzma", .lzma),
        (".cab", .cab),
        (".iso", .iso),
        (".cpio", .cpio),
        (".dmg", .dmg),
        (".jar", .zip),
        (".war", .zip),
        (".apk", .zip),
        (".xpi", .zip),
        (".epub", .zip)
    ]

    static func detect(_ url: URL) -> ArchiveFormat? {
        let lower = url.lastPathComponent.lowercased()

        // Multi-volume archives: name.7z.001, name.zip.002, name.rar.003.
        if let range = lower.range(of: #"\.\d{3}$"#, options: .regularExpression) {
            let stem = String(lower[..<range.lowerBound])
            if let detected = detectName(stem) {
                return detected
            }
        }

        return detectName(lower)
    }

    private static func detectName(_ lower: String) -> ArchiveFormat? {
        for (suffix, format) in suffixTable where lower.hasSuffix(suffix) {
            return format
        }
        return nil
    }

    /// "设计稿.tar.gz" -> "设计稿"; "备份.7z.001" -> "备份".
    static func baseName(for url: URL) -> String {
        var name = url.lastPathComponent
        let lower = name.lowercased()

        if let range = lower.range(of: #"\.\d{3}$"#, options: .regularExpression) {
            name = String(name[..<range.lowerBound])
        }

        let lowerStem = name.lowercased()
        for (suffix, _) in suffixTable where lowerStem.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
            break
        }

        return name.isEmpty ? "解压文件" : name
    }

    static func isArchive(_ url: URL) -> Bool {
        detect(url) != nil
    }
}

struct ArchiveEntry: Hashable {
    let path: String
    let isDirectory: Bool
    let size: Int64
    let packedSize: Int64
    let modified: Date?
    let method: String?
    let encrypted: Bool

    var name: String {
        (path as NSString).lastPathComponent
    }
}

struct ArchiveSnapshot {
    let url: URL
    let format: ArchiveFormat
    let entries: [ArchiveEntry]
    let archiveSize: Int64
    let loadedAt: Date

    var totalSize: Int64 {
        entries.reduce(into: 0) { result, entry in
            if !entry.isDirectory { result += entry.size }
        }
    }

    var packedPayloadSize: Int64 {
        entries.reduce(into: 0) { result, entry in
            if !entry.isDirectory { result += entry.packedSize }
        }
    }

    var fileCount: Int {
        entries.reduce(into: 0) { result, entry in
            if !entry.isDirectory { result += 1 }
        }
    }

    var directoryCount: Int {
        entries.filter(\.isDirectory).count
    }

    var hasEncryptedEntries: Bool {
        entries.contains(where: \.encrypted)
    }
}

enum DestinationMode: String, Codable {
    case sameFolder
    case desktop
    case documents
    case downloads
    case choose
    case custom
}
