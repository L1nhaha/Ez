import CoreFoundation
import Foundation

enum WindowsZipError: LocalizedError {
    case notZip
    case zip64Unsupported
    case encryptedUnsupported
    case dataDescriptorUnsupported
    case malformed
    case fileNameTooLong(String)

    var errorDescription: String? {
        switch self {
        case .notZip:
            return "这不是有效的 ZIP 压缩包。"
        case .zip64Unsupported:
            return "旧版 Windows 兼容模式暂不支持 ZIP64 或超过 4 GB 的 ZIP。"
        case .encryptedUnsupported:
            return "旧版 Windows 兼容模式不支持加密 ZIP。请取消密码后再创建。"
        case .dataDescriptorUnsupported:
            return "旧版 Windows 兼容模式不支持这种 ZIP 数据布局。"
        case .malformed:
            return "ZIP 文件结构无法读取。"
        case .fileNameTooLong(let name):
            return "压缩包内文件名过长：\(name)"
        }
    }
}

/// Re-encodes ZIP entry names for the legacy Windows Explorer ZIP reader.
/// It uses CP936/GBK without the ZIP UTF-8 flag and replaces characters that
/// Windows cannot represent in a file name.
enum WindowsZip {
    private static let gbkEncoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0421))
    )
    private static let invalidCharacters = Set("<>:\"\\|?*")
    private static let reservedNames: Set<String> = [
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"
    ]

    // MARK: - Detection

    /// Returns source-relative paths that would be unsafe or ambiguous on Windows.
    static func scan(_ sources: [URL]) -> [String] {
        var problems = Set<String>()
        var seen = Set<String>()

        for source in sources {
            let parent = source.deletingLastPathComponent()
            let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            inspect(path: source.lastPathComponent, problems: &problems, seen: &seen)
            if !isDirectory {
                continue
            }

            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let enumerator = FileManager.default.enumerator(
                at: source,
                includingPropertiesForKeys: keys,
                options: []
            ) else { continue }

            while let item = enumerator.nextObject() as? URL {
                let relative = relativePath(item, from: parent)
                if MacMetadata.isMetadata(relative) { continue }
                let values = try? item.resourceValues(forKeys: Set(keys))
                if values?.isSymbolicLink == true {
                    problems.insert(relative)
                    continue
                }
                inspect(path: relative, problems: &problems, seen: &seen)
            }
        }

        return problems.sorted()
    }

    private static func inspect(path: String, problems: inout Set<String>, seen: inout Set<String>) {
        if !isSafePath(path) {
            problems.insert(path)
        }
        let key = path.lowercased()
        if !seen.insert(key).inserted {
            problems.insert(path)
        }
    }

    private static func relativePath(_ url: URL, from parent: URL) -> String {
        let parentPath = parent.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        if path.hasPrefix(parentPath + "/") {
            return String(path.dropFirst(parentPath.count + 1))
        }
        return url.lastPathComponent
    }

    static func isSafePath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty else { return false }
        for component in components {
            if !isSafeComponent(String(component)) { return false }
        }
        guard let encoded = path.data(using: gbkEncoding, allowLossyConversion: false) else { return false }
        return encoded.count <= 240
    }

    static func isSafeComponent(_ component: String) -> Bool {
        guard !component.isEmpty, component != ".", component != ".." else { return false }
        if component.hasSuffix(" ") || component.hasSuffix(".") { return false }
        for scalar in component.unicodeScalars {
            if scalar.value < 0x20 || invalidCharacters.contains(Character(scalar)) {
                return false
            }
        }
        let stem = component.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init)?.uppercased() ?? component.uppercased()
        if reservedNames.contains(stem) { return false }
        return component.data(using: gbkEncoding, allowLossyConversion: false) != nil
    }

    // MARK: - Legacy rewrite

    static func rewriteLegacy(at archiveURL: URL) throws {
        let manager = FileManager.default
        let fileSize = UInt64((try? archiveURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard fileSize >= 22 else { throw WindowsZipError.notZip }

        let source = try FileHandle(forReadingFrom: archiveURL)
        defer { try? source.close() }

        let tailLength = Int(min(fileSize, 65_557))
        try source.seek(toOffset: fileSize - UInt64(tailLength))
        guard let tail = try source.read(upToCount: tailLength) else { throw WindowsZipError.notZip }
        guard let eocdIndex = findEOCD(in: tail), eocdIndex + 22 <= tail.count else {
            throw WindowsZipError.notZip
        }

        let entriesOnDisk = tail.u16(eocdIndex + 8)
        let totalEntries = tail.u16(eocdIndex + 10)
        let centralSize = tail.u32(eocdIndex + 12)
        let centralOffset = tail.u32(eocdIndex + 16)
        let commentLength = Int(tail.u16(eocdIndex + 20))

        guard entriesOnDisk != 0xFFFF, totalEntries != 0xFFFF,
              centralSize != 0xFFFF_FFFF, centralOffset != 0xFFFF_FFFF,
              eocdIndex + 22 + commentLength <= tail.count else {
            throw WindowsZipError.zip64Unsupported
        }
        guard UInt64(centralOffset) + UInt64(centralSize) <= fileSize else {
            throw WindowsZipError.malformed
        }

        try source.seek(toOffset: UInt64(centralOffset))
        guard let centralData = try source.read(upToCount: Int(centralSize)) else {
            throw WindowsZipError.malformed
        }

        var entries: [ZipEntry] = []
        var position = 0
        for _ in 0..<Int(totalEntries) {
            guard position + 46 <= centralData.count, centralData.u32(position) == 0x0201_4b50 else {
                throw WindowsZipError.malformed
            }
            let versionMadeBy = centralData.u16(position + 4)
            let versionNeeded = centralData.u16(position + 6)
            let flags = centralData.u16(position + 8)
            let method = centralData.u16(position + 10)
            let modTime = centralData.u16(position + 12)
            let modDate = centralData.u16(position + 14)
            let crc = centralData.u32(position + 16)
            let compressedSize = centralData.u32(position + 20)
            let uncompressedSize = centralData.u32(position + 24)
            let nameLength = Int(centralData.u16(position + 28))
            let extraLength = Int(centralData.u16(position + 30))
            let commentLength = Int(centralData.u16(position + 32))
            let diskStart = centralData.u16(position + 34)
            let internalAttributes = centralData.u16(position + 36)
            let externalAttributes = centralData.u32(position + 38)
            let localOffset = centralData.u32(position + 42)
            let next = position + 46 + nameLength + extraLength + commentLength
            guard next <= centralData.count, nameLength > 0 else { throw WindowsZipError.malformed }

            let nameData = centralData.subdata(in: (position + 46)..<(position + 46 + nameLength))
            guard let name = String(data: nameData, encoding: (flags & 0x0800) != 0 ? .utf8 : .isoLatin1),
                  !name.isEmpty else { throw WindowsZipError.malformed }

            if flags & 0x0001 != 0 || method == 99 {
                throw WindowsZipError.encryptedUnsupported
            }
            if compressedSize == 0xFFFF_FFFF || uncompressedSize == 0xFFFF_FFFF ||
                localOffset == 0xFFFF_FFFF || diskStart != 0 {
                throw WindowsZipError.zip64Unsupported
            }

            entries.append(ZipEntry(
                versionMadeBy: versionMadeBy,
                versionNeeded: versionNeeded,
                flags: flags,
                method: method,
                modTime: modTime,
                modDate: modDate,
                crc: crc,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                name: name,
                localOffset: localOffset,
                internalAttributes: internalAttributes,
                externalAttributes: externalAttributes
            ))
            position = next
        }

        let safeNames = plannedNames(for: entries.map(\.name))
        let temporaryURL = archiveURL.deletingLastPathComponent()
            .appendingPathComponent(".archivex-gbk-\(UUID().uuidString).zip")
        manager.createFile(atPath: temporaryURL.path, contents: nil)
        let output = try FileHandle(forWritingTo: temporaryURL)

        var outputOffset: UInt64 = 0
        var centralRecords = Data()
        var centralEntries: [(entry: ZipEntry, localOffset: UInt32, nameData: Data)] = []

        do {
            for (index, entry) in entries.enumerated() {
                guard let encodedName = safeNames[index].data(using: gbkEncoding, allowLossyConversion: false) else {
                    throw WindowsZipError.fileNameTooLong(entry.name)
                }
                guard encodedName.count <= Int(UInt16.max) else {
                    throw WindowsZipError.fileNameTooLong(entry.name)
                }

                guard entry.localOffset <= fileSize else { throw WindowsZipError.malformed }
                try source.seek(toOffset: UInt64(entry.localOffset))
                guard let localHeader = try source.read(upToCount: 30), localHeader.count == 30,
                      localHeader.u32(0) == 0x0403_4b50 else {
                    throw WindowsZipError.malformed
                }
                let localFlags = localHeader.u16(6)
                let localNameLength = Int(localHeader.u16(26))
                let localExtraLength = Int(localHeader.u16(28))
                if localFlags & 0x0008 != 0 {
                    throw WindowsZipError.dataDescriptorUnsupported
                }
                let dataStart = UInt64(entry.localOffset) + 30 + UInt64(localNameLength) + UInt64(localExtraLength)
                guard dataStart + UInt64(entry.compressedSize) <= fileSize else {
                    throw WindowsZipError.malformed
                }

                let localOffset = UInt32(outputOffset)
                var local = Data()
                local.appendLE(UInt32(0x0403_4b50))
                local.appendLE(entry.versionNeeded)
                local.appendLE(entry.flags & ~UInt16(0x0800))
                local.appendLE(entry.method)
                local.appendLE(entry.modTime)
                local.appendLE(entry.modDate)
                local.appendLE(entry.crc)
                local.appendLE(entry.compressedSize)
                local.appendLE(entry.uncompressedSize)
                local.appendLE(UInt16(encodedName.count))
                local.appendLE(UInt16(0))
                local.append(encodedName)

                try output.write(contentsOf: local)
                outputOffset += UInt64(local.count)
                try source.seek(toOffset: dataStart)
                try copyBytes(from: source, count: UInt64(entry.compressedSize), to: output)
                outputOffset += UInt64(entry.compressedSize)
                guard outputOffset <= UInt64(UInt32.max) else {
                    throw WindowsZipError.zip64Unsupported
                }
                centralEntries.append((entry, localOffset, encodedName))
            }

            let centralOffsetNew = UInt32(outputOffset)
            for item in centralEntries {
                let entry = item.entry
                var record = Data()
                record.appendLE(UInt32(0x0201_4b50))
                record.appendLE(entry.versionMadeBy)
                record.appendLE(entry.versionNeeded)
                record.appendLE(entry.flags & ~UInt16(0x0800))
                record.appendLE(entry.method)
                record.appendLE(entry.modTime)
                record.appendLE(entry.modDate)
                record.appendLE(entry.crc)
                record.appendLE(entry.compressedSize)
                record.appendLE(entry.uncompressedSize)
                record.appendLE(UInt16(item.nameData.count))
                record.appendLE(UInt16(0))
                record.appendLE(UInt16(0))
                record.appendLE(UInt16(0))
                record.appendLE(entry.internalAttributes)
                record.appendLE(entry.externalAttributes)
                record.appendLE(item.localOffset)
                record.append(item.nameData)
                centralRecords.append(record)
            }

            try output.write(contentsOf: centralRecords)
            outputOffset += UInt64(centralRecords.count)
            guard centralEntries.count <= Int(UInt16.max),
                  centralRecords.count <= Int(UInt32.max),
                  outputOffset <= UInt64(UInt32.max) else {
                throw WindowsZipError.zip64Unsupported
            }

            var eocd = Data()
            eocd.appendLE(UInt32(0x0605_4b50))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(0))
            eocd.appendLE(UInt16(centralEntries.count))
            eocd.appendLE(UInt16(centralEntries.count))
            eocd.appendLE(UInt32(centralRecords.count))
            eocd.appendLE(centralOffsetNew)
            eocd.appendLE(UInt16(0))
            try output.write(contentsOf: eocd)
            try output.close()

            _ = try manager.replaceItemAt(
                archiveURL,
                withItemAt: temporaryURL,
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
        } catch {
            try? output.close()
            try? manager.removeItem(at: temporaryURL)
            throw error
        }
    }

    // MARK: - Names

    private static func plannedNames(for names: [String]) -> [String] {
        var usedNames: [String: Set<String>] = [:]
        var directoryMap: [String: String] = [:]
        var result = [String?](repeating: nil, count: names.count)

        func uniqueName(_ base: String, parent: String, isDirectory: Bool) -> String {
            let parentKey = parent.lowercased()
            var used = usedNames[parentKey] ?? []
            var candidate = base
            if used.contains(candidate.lowercased()) {
                let ext = (base as NSString).pathExtension
                let stem = ext.isEmpty ? base : (base as NSString).deletingPathExtension
                var index = 2
                repeat {
                    candidate = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
                    index += 1
                } while used.contains(candidate.lowercased())
            }
            used.insert(candidate.lowercased())
            usedNames[parentKey] = used
            return candidate
        }

        func ensureDirectory(_ original: String) -> String {
            if original.isEmpty { return "" }
            if let existing = directoryMap[original] { return existing }
            let components = original.split(separator: "/").map(String.init)
            guard let last = components.last else { return "" }
            let parentOriginal = components.dropLast().joined(separator: "/")
            let parent = ensureDirectory(parentOriginal)
            let safe = uniqueName(sanitizeComponent(last), parent: parent, isDirectory: true)
            let path = parent.isEmpty ? safe : parent + "/" + safe
            directoryMap[original] = path
            return path
        }

        let order = names.indices.sorted { lhs, rhs in
            let l = names[lhs].split(separator: "/").count
            let r = names[rhs].split(separator: "/").count
            if l != r { return l < r }
            let ldir = names[lhs].hasSuffix("/")
            let rdir = names[rhs].hasSuffix("/")
            if ldir != rdir { return ldir }
            return names[lhs] < names[rhs]
        }

        for index in order {
            let original = names[index]
            let isDirectory = original.hasSuffix("/")
            let clean = isDirectory ? String(original.dropLast()) : original
            let components = clean.split(separator: "/").map(String.init)
            guard let last = components.last else { continue }
            let parentOriginal = components.dropLast().joined(separator: "/")
            let parent = ensureDirectory(parentOriginal)
            let safeBase = uniqueName(sanitizeComponent(last), parent: parent, isDirectory: isDirectory)
            let safe = parent.isEmpty ? safeBase : parent + "/" + safeBase
            if isDirectory {
                directoryMap[clean] = safe
            }
            result[index] = safe + (isDirectory ? "/" : "")
        }

        return result.map { $0 ?? "_" }
    }

    private static func sanitizeComponent(_ component: String) -> String {
        var value = component.precomposedStringWithCanonicalMapping
        var output = ""
        for character in value {
            if character.unicodeScalars.contains(where: { $0.value < 0x20 }) || invalidCharacters.contains(character) {
                output.append("_")
            } else if String(character).data(using: gbkEncoding, allowLossyConversion: false) == nil {
                output.append("_")
            } else {
                output.append(character)
            }
        }
        value = output
        let trimmed = value.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        if trimmed != value {
            value = trimmed + "_"
        }
        if value.isEmpty { value = "_" }
        let stem = value.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init)?.uppercased() ?? value.uppercased()
        if reservedNames.contains(stem) {
            value = "_" + value
        }
        while let data = value.data(using: gbkEncoding, allowLossyConversion: false), data.count > 220, !value.isEmpty {
            value.removeLast()
        }
        return value.isEmpty ? "_" : value
    }

    // MARK: - ZIP records

    private struct ZipEntry {
        let versionMadeBy: UInt16
        let versionNeeded: UInt16
        let flags: UInt16
        let method: UInt16
        let modTime: UInt16
        let modDate: UInt16
        let crc: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let name: String
        let localOffset: UInt32
        let internalAttributes: UInt16
        let externalAttributes: UInt32
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        var index = data.count - 22
        while index >= 0 {
            if data.u32(index) == 0x0605_4b50 {
                let commentLength = Int(data.u16(index + 20))
                if index + 22 + commentLength <= data.count { return index }
            }
            index -= 1
        }
        return nil
    }

    private static func copyBytes(from source: FileHandle, count: UInt64, to output: FileHandle) throws {
        var remaining = count
        while remaining > 0 {
            let amount = Int(min(remaining, 64 * 1024))
            guard let chunk = try source.read(upToCount: amount), !chunk.isEmpty else {
                throw WindowsZipError.malformed
            }
            try output.write(contentsOf: chunk)
            remaining -= UInt64(chunk.count)
        }
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func u32(_ offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }

    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
