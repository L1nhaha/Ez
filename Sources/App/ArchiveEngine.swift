import Foundation

enum ArchiveEngineError: LocalizedError {
    case toolMissing
    case passwordRequired
    case cancelled
    case notAnArchive
    case failed(String)
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .toolMissing:
            return "找不到内置的 7-Zip 引擎。请重新构建并安装 Ez易压。"
        case .passwordRequired:
            return "该压缩包需要密码。"
        case .cancelled:
            return "操作已取消。"
        case .notAnArchive:
            return "无法识别这个压缩包，文件可能已损坏或格式不受支持。"
        case .failed(let message):
            return message
        case .launchFailed(let message):
            return "无法启动解压引擎：\(message)"
        }
    }
}

struct ProcessOutcome {
    let status: Int32
    let output: String
}

/// Thin, synchronous wrapper around the bundled 7-Zip CLI. Callers should invoke
/// these methods from a background queue; the UI uses the progress callback.
final class ArchiveEngine {
    static let shared = ArchiveEngine()

    private let lock = NSLock()
    private var currentProcess: Process?
    private var cancelRequested = false

    private init() {}

    // MARK: - Public operations

    func list(archiveURL: URL, password: String? = nil) throws -> ArchiveSnapshot {
        let tool = try toolURL()
        if let format = ArchiveFormat.detect(archiveURL), format.isCompressedTar {
            return try listCompressedTar(archiveURL: archiveURL, format: format, tool: tool)
        }
        var arguments = ["l", "-bd", "-slt", "-ba", "-sccUTF-8"]
        if let password, !password.isEmpty {
            arguments.append("-p\(password)")
        }
        arguments.append(contentsOf: ["--", archiveURL.path])

        let outcome = try run(tool: tool, arguments: arguments, currentDirectory: nil, wantsProgress: false)
        try validate(outcome, context: .listing, passwordProvided: !(password ?? "").isEmpty)

        let entries = ArchiveListParser.parse(outcome.output)
        return ArchiveSnapshot(
            url: archiveURL,
            format: ArchiveFormat.detect(archiveURL) ?? .other,
            entries: entries,
            archiveSize: fileSize(archiveURL),
            loadedAt: Date()
        )
    }

    @discardableResult
    func extract(
        archiveURL: URL,
        entries: [String],
        destination: URL,
        password: String? = nil,
        progress: ((Double?) -> Void)? = nil
    ) throws -> URL {
        let tool = try toolURL()
        if let format = ArchiveFormat.detect(archiveURL), format.isCompressedTar {
            return try extractCompressedTar(
                archiveURL: archiveURL,
                entries: entries,
                destination: destination,
                tool: tool,
                progress: progress
            )
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var arguments = [
            "x", "-y", "-aoa", "-bso0", "-bsp1", "-sccUTF-8",
            "-o\(destination.path)"
        ]
        if let password, !password.isEmpty {
            arguments.append("-p\(password)")
        }
        if !entries.isEmpty {
            arguments.append("-spd")
        }
        if AppSettings.excludeMacMetadata {
            arguments.append(contentsOf: MacMetadata.exclusionArguments)
        }
        arguments.append("--")
        arguments.append(archiveURL.path)
        arguments.append(contentsOf: entries)

        let outcome = try run(
            tool: tool,
            arguments: arguments,
            currentDirectory: nil,
            wantsProgress: true,
            progress: progress
        )
        try validate(outcome, context: .extraction, passwordProvided: !(password ?? "").isEmpty)
        return destination
    }

    func test(archiveURL: URL, password: String? = nil) throws {
        let tool = try toolURL()
        if let format = ArchiveFormat.detect(archiveURL), format.isCompressedTar {
            let (directory, innerTar) = try decompressTarOuter(archiveURL: archiveURL, tool: tool)
            defer { try? FileManager.default.removeItem(at: directory) }
            try test(archiveURL: innerTar, password: nil)
            return
        }
        var arguments = ["t", "-bd", "-bso0", "-sccUTF-8"]
        if let password, !password.isEmpty {
            arguments.append("-p\(password)")
        }
        arguments.append(contentsOf: ["--", archiveURL.path])
        let outcome = try run(tool: tool, arguments: arguments, currentDirectory: nil, wantsProgress: false)
        try validate(outcome, context: .test, passwordProvided: !(password ?? "").isEmpty)
    }

    @discardableResult
    func compress(
        sources: [URL],
        destination: URL,
        format: ArchiveFormat,
        level: Int,
        password: String? = nil,
        legacyWindowsZip: Bool = false,
        progress: ((Double?) -> Void)? = nil
    ) throws -> URL {
        guard !sources.isEmpty else {
            throw ArchiveEngineError.failed("没有可压缩的项目。")
        }
        let tool = try toolURL()
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }

        let parent = FileName.commonParent(of: sources)
        let relativeSources = sources.map { url -> String in
            let parentPath = parent.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            if path == parentPath { return url.lastPathComponent }
            if path.hasPrefix(parentPath + "/") {
                return String(path.dropFirst(parentPath.count + 1))
            }
            return url.lastPathComponent
        }

        if legacyWindowsZip && format != .zip {
            throw ArchiveEngineError.failed("旧版 Windows 兼容模式只能用于 ZIP 格式。")
        }
        if format.isTarContainer {
            return try compressTar(
                tool: tool,
                format: format,
                sources: sources,
                relativeSources: relativeSources,
                parent: parent,
                destination: destination,
                level: level,
                progress: progress
            )
        }

        var arguments = [
            "a", "-t\(format.creationExtension)", "-mx=\(level)", "-mmt=on",
            "-y", "-bso0", "-bsp1", "-sccUTF-8"
        ]
        if let password, !password.isEmpty {
            arguments.append("-p\(password)")
            if format == .sevenZip {
                arguments.append("-mhe=on")
            } else if format == .zip {
                arguments.append("-mem=AES256")
            }
        }
        if AppSettings.excludeMacMetadata {
            arguments.append(contentsOf: MacMetadata.exclusionArguments)
        }
        arguments.append("--")
        arguments.append(destination.path)
        arguments.append(contentsOf: relativeSources)

        let outcome = try run(
            tool: tool,
            arguments: arguments,
            currentDirectory: parent,
            wantsProgress: true,
            progress: progress
        )
        try validate(outcome, context: .compression, passwordProvided: !(password ?? "").isEmpty)
        if legacyWindowsZip {
            guard (password ?? "").isEmpty else {
                throw WindowsZipError.encryptedUnsupported
            }
            try WindowsZip.rewriteLegacy(at: destination)
        }
        return destination
    }

    private func compressTar(
        tool: URL,
        format: ArchiveFormat,
        sources: [URL],
        relativeSources: [String],
        parent: URL,
        destination: URL,
        level: Int,
        progress: ((Double?) -> Void)?
    ) throws -> URL {
        let tarTool = URL(fileURLWithPath: "/usr/bin/tar")
        guard FileManager.default.isExecutableFile(atPath: tarTool.path) else {
            throw ArchiveEngineError.failed("找不到系统 tar 工具，无法创建 TAR 压缩包。")
        }

        var arguments: [String]
        switch format {
        case .tar: arguments = ["-cf", destination.path]
        case .tarGzip: arguments = ["-czf", destination.path]
        case .tarBzip2: arguments = ["-cjf", destination.path]
        case .tarXz: arguments = ["-cJf", destination.path]
        default:
            throw ArchiveEngineError.failed("不支持的 TAR 压缩格式。")
        }

        if AppSettings.excludeMacMetadata {
            var patterns = Set(MacMetadata.exclusionPatterns)
            patterns.formUnion(patterns.map { "*/" + $0 })
            for pattern in patterns.sorted() {
                arguments.append("--exclude=\(pattern)")
            }
        }
        arguments.append(contentsOf: relativeSources)

        progress?(nil)
        let outcome = try run(
            tool: tarTool,
            arguments: arguments,
            currentDirectory: parent,
            wantsProgress: false,
            environmentOverrides: ["COPYFILE_DISABLE": "1"]
        )
        try validate(outcome, context: .compression, passwordProvided: true)
        progress?(1.0)
        return destination
    }

    private func listCompressedTar(archiveURL: URL, format: ArchiveFormat, tool: URL) throws -> ArchiveSnapshot {
        let (directory, innerTar) = try decompressTarOuter(archiveURL: archiveURL, tool: tool)
        defer { try? FileManager.default.removeItem(at: directory) }
        let innerSnapshot = try list(archiveURL: innerTar, password: nil)
        return ArchiveSnapshot(
            url: archiveURL,
            format: format,
            entries: innerSnapshot.entries,
            archiveSize: fileSize(archiveURL),
            loadedAt: Date()
        )
    }

    @discardableResult
    private func extractCompressedTar(
        archiveURL: URL,
        entries: [String],
        destination: URL,
        tool: URL,
        progress: ((Double?) -> Void)?
    ) throws -> URL {
        progress?(nil)
        let (directory, innerTar) = try decompressTarOuter(archiveURL: archiveURL, tool: tool)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try extract(
            archiveURL: innerTar,
            entries: entries,
            destination: destination,
            password: nil,
            progress: progress
        )
    }

    /// 7-Zip's command-line listing of .tar.gz/.tar.bz2/.tar.xz stops at the
    /// inner .tar file. Decompress that outer layer to a temporary directory,
    /// then reuse the regular 7-Zip TAR parser and extractor.
    private func decompressTarOuter(archiveURL: URL, tool: URL) throws -> (URL, URL) {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory
            .appendingPathComponent("Ez-Tar-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        let arguments = [
            "x", "-y", "-bd", "-bso0", "-sccUTF-8",
            "-o\(directory.path)", "--", archiveURL.path
        ]
        let outcome: ProcessOutcome
        do {
            outcome = try run(
                tool: tool,
                arguments: arguments,
                currentDirectory: nil,
                wantsProgress: false
            )
            try validate(outcome, context: .extraction, passwordProvided: true)
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }

        let contents = (try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let regularFiles = contents.filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        if let tar = regularFiles.first(where: { $0.pathExtension.lowercased() == "tar" }) ?? regularFiles.first {
            return (directory, tar)
        }

        try? manager.removeItem(at: directory)
        throw ArchiveEngineError.failed("这不是有效的 TAR 压缩包。")
    }

    func cancel() {
        lock.lock()
        cancelRequested = true
        let process = currentProcess
        lock.unlock()
        if process?.isRunning == true {
            process?.terminate()
        }
    }

    // MARK: - Process plumbing

    private enum Context {
        case listing
        case extraction
        case test
        case compression
    }

    private func toolURL() throws -> URL {
        let fileManager = FileManager.default
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "7zz", withExtension: nil),
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/7zz"),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications/Ez易压.app/Contents/Resources/7zz"),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications/Ez.app/Contents/Resources/7zz")
        ]
        for candidate in candidates {
            if let candidate, fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw ArchiveEngineError.toolMissing
    }

    private func run(
        tool: URL,
        arguments: [String],
        currentDirectory: URL?,
        wantsProgress: Bool,
        environmentOverrides: [String: String] = [:],
        progress: ((Double?) -> Void)? = nil
    ) throws -> ProcessOutcome {
        lock.lock()
        cancelRequested = false
        lock.unlock()

        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory
        process.standardInput = FileHandle.nullDevice

        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["LANG"] = "en_US.UTF-8"
        for (key, value) in environmentOverrides {
            environment[key] = value
        }
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        lock.lock()
        currentProcess = process
        lock.unlock()

        do {
            try process.run()
        } catch {
            lock.lock()
            currentProcess = nil
            lock.unlock()
            throw ArchiveEngineError.launchFailed(error.localizedDescription)
        }

        let handle = pipe.fileHandleForReading
        let descriptor = handle.fileDescriptor
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var lastPercent = -1

        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                break
            }
            if count == 0 { break }
            data.append(buffer, count: count)

            if wantsProgress, let progress {
                let tail = data.suffix(512)
                if let percent = Self.lastPercent(in: Data(tail)), percent != lastPercent {
                    lastPercent = percent
                    progress(Double(percent) / 100.0)
                }
            }
        }

        process.waitUntilExit()

        lock.lock()
        currentProcess = nil
        let wasCancelled = cancelRequested
        cancelRequested = false
        lock.unlock()

        if wasCancelled {
            throw ArchiveEngineError.cancelled
        }

        let output = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return ProcessOutcome(status: process.terminationStatus, output: output)
    }

    private func validate(_ outcome: ProcessOutcome, context: Context, passwordProvided: Bool) throws {
        guard outcome.status == 0 else {
            let message = sanitizedOutput(outcome.output)
            let lower = message.lowercased()

            if lower.contains("wrong password")
                || lower.contains("password is incorrect")
                || lower.contains("enter password")
                || lower.contains("cannot open encrypted archive")
                || (lower.contains("encrypted") && lower.contains("password")) {
                throw ArchiveEngineError.passwordRequired
            }

            // 7-Zip exits with "Break signaled" when it wants a password but
            // stdin is /dev/null. This is the common result for AES ZIP and
            // payload-encrypted 7z archives when no password was supplied.
            if context != .compression,
               !passwordProvided,
               lower.contains("break signaled") {
                throw ArchiveEngineError.passwordRequired
            }
            if lower.contains("can not open the file as archive")
                || lower.contains("cannot open the file as archive")
                || lower.contains("is not archive")
                || lower.contains("can't open as archive") {
                throw ArchiveEngineError.notAnArchive
            }
            if lower.contains("no space left") {
                throw ArchiveEngineError.failed("磁盘空间不足，无法完成操作。")
            }

            let fallback: String
            switch context {
            case .listing: fallback = "无法读取这个压缩包。"
            case .extraction: fallback = "解压失败。"
            case .test: fallback = "压缩包测试失败。"
            case .compression: fallback = "创建压缩包失败。"
            }
            throw ArchiveEngineError.failed(message.isEmpty ? fallback : message)
        }
    }

    private func sanitizedOutput(_ output: String) -> String {
        let withoutControls = output.unicodeScalars.map { scalar -> Character in
            if scalar.value == 8 || scalar.value == 13 || scalar.value == 9 {
                return " "
            }
            if scalar.value < 32 && scalar.value != 10 {
                return " "
            }
            return Character(scalar)
        }
        let text = String(withoutControls)
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("0M Scan") }
        return lines.suffix(5).joined(separator: "\n")
    }

    private func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private static func lastPercent(in data: Data) -> Int? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,3})%"#) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, range: range)
        guard let last = matches.last, last.numberOfRanges > 1,
              let valueRange = Range(last.range(at: 1), in: text),
              let value = Int(text[valueRange]) else { return nil }
        return min(100, max(0, value))
    }
}

enum ArchiveListParser {
    static func parse(_ output: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var seen = Set<String>()
        var block: [String: String] = [:]

        func commitBlock() {
            guard let rawPath = block["path"], !rawPath.isEmpty else {
                block.removeAll()
                return
            }
            let entry = makeEntry(fields: block)
            block.removeAll()
            guard let entry, !entry.path.isEmpty, entry.path != "." else { return }
            if seen.insert(entry.path).inserted {
                entries.append(entry)
            }
        }

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                commitBlock()
                continue
            }

            if let compact = parseCompactLine(rawLine) {
                let entry = makeEntry(fields: compact)
                if let entry, seen.insert(entry.path).inserted {
                    entries.append(entry)
                }
                continue
            }

            if let range = line.range(of: " = ") {
                let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces).lowercased()
                let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !key.isEmpty {
                    block[key] = value
                }
            }
        }
        commitBlock()

        return entries
    }

    /// 7-Zip 26.00 can emit compact tab-separated records with -slt; 26.05 emits
    /// the classic key/value blocks. Support both so the app does not depend on a
    /// particular 7-Zip build.
    private static func parseCompactLine(_ rawLine: String) -> [String: String]? {
        guard rawLine.contains("path="), rawLine.contains("\t") else { return nil }
        guard let pathRange = rawLine.range(of: "path=") else { return nil }
        let record = String(rawLine[pathRange.lowerBound...])
        var fields: [String: String] = [:]

        for component in record.components(separatedBy: "\t") {
            guard let equals = component.firstIndex(of: "=") else { continue }
            let key = String(component[..<equals]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = String(component[component.index(after: equals)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                fields[key] = value
            }
        }

        guard fields["path"] != nil else { return nil }
        return fields
    }

    private static func makeEntry(fields: [String: String]) -> ArchiveEntry? {
        guard let rawPath = fields["path"] ?? fields["name"], !rawPath.isEmpty else { return nil }
        var path = rawPath.replacingOccurrences(of: "\\", with: "/")
        while path.hasPrefix("./") { path.removeFirst(2) }
        while path.hasPrefix("/") { path.removeFirst() }
        if path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        guard !path.isEmpty, path != "." else { return nil }

        let folderValue = (fields["folder"] ?? fields["fold"] ?? "").lowercased()
        let attributes = fields["attributes"] ?? fields["attr"] ?? ""
        let method = fields["method"] ?? fields["meth"]
        let isDirectory = folderValue == "+"
            || folderValue == "1"
            || folderValue == "true"
            || attributes.hasPrefix("D")
            || attributes.hasPrefix("d")

        let size = int64(fields["size"] ?? fields["unco"])
        let packed = int64(fields["packed size"] ?? fields["comp"])
        let date = parseDate(fields["modified"] ?? fields["time"])

        let encryptedValue = (fields["encrypted"] ?? "").lowercased()
        let methodLower = (method ?? "").lowercased()
        let encrypted = encryptedValue == "+"
            || encryptedValue == "yes"
            || methodLower.contains("aes")
            || methodLower.contains("zipcrypto")
            || methodLower.contains("7zaes")

        return ArchiveEntry(
            path: path,
            isDirectory: isDirectory,
            size: isDirectory ? 0 : size,
            packedSize: isDirectory ? 0 : packed,
            modified: date,
            method: method?.isEmpty == false ? method : nil,
            encrypted: encrypted
        )
    }

    private static func int64(_ value: String?) -> Int64 {
        guard let value else { return 0 }
        let digits = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return Int64(digits) ?? 0
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard var value, !value.isEmpty else { return nil }
        value = value.replacingOccurrences(of: #"\.\d+$"#, with: "", options: .regularExpression)
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let date = formatter.date(from: value) { return date }

        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: value)
    }
}
