import AppKit
import UniformTypeIdentifiers

struct ArchiveExportItem {
    let path: String
    let name: String
    let isDirectory: Bool
}

/// A nested archive extracted to a temporary location. The preview window owns
/// one reference while the level is visible; copy and drag operations can keep
/// additional references so navigating back never removes a file mid-export.
final class ArchiveTemporaryArchive {
    let directory: URL
    let fileURL: URL

    private let lock = NSLock()
    private var uiReleased = false
    private var leases = 0
    private var cleaned = false

    init(directory: URL, fileURL: URL) {
        self.directory = directory
        self.fileURL = fileURL
    }

    func retain() {
        lock.lock()
        if !cleaned {
            leases += 1
        }
        lock.unlock()
    }

    func release() {
        lock.lock()
        leases = max(0, leases - 1)
        let shouldClean = shouldCleanLocked()
        lock.unlock()
        if shouldClean {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    func releaseFromUI() {
        lock.lock()
        uiReleased = true
        let shouldClean = shouldCleanLocked()
        lock.unlock()
        if shouldClean {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func shouldCleanLocked() -> Bool {
        guard uiReleased, leases <= 0, !cleaned else { return false }
        cleaned = true
        return true
    }
}

/// Owns the temporary directories that back file URLs placed on the pasteboard.
/// Finder needs those files to still exist when the user later presses ⌘V, so
/// they deliberately outlive the preview window and are removed once the
/// pasteboard is replaced (or at the next launch if the pasteboard no longer
/// references them).
final class ClipboardStaging {
    static let shared = ClipboardStaging()

    private let fileManager = FileManager.default
    private let pasteboard: NSPasteboard
    private let root: URL
    private var prepared = false
    private var activeDirectory: URL?
    private var observedChangeCount = -1
    private var timer: Timer?

    init(pasteboard: NSPasteboard = .general, root: URL? = nil) {
        self.pasteboard = pasteboard
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.root = root ?? caches.appendingPathComponent("Ez/Clipboard", isDirectory: true)
    }

    func prepare() {
        guard !prepared else { return }
        prepared = true
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)

        let referenced = referencedDirectories()
        let existing = (try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: []
        )) ?? []
        for directory in existing where !referenced.contains(directory.standardizedFileURL) {
            try? fileManager.removeItem(at: directory)
        }

        if let current = referenced.first(where: { fileManager.fileExists(atPath: $0.path) }) {
            activeDirectory = current
            observedChangeCount = pasteboard.changeCount
            startMonitoring()
        }
    }

    func makeDirectory() throws -> URL {
        prepare()
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func adopt(_ directory: URL) {
        prepare()
        let previous = activeDirectory
        activeDirectory = directory.standardizedFileURL
        if let previous, previous != activeDirectory {
            try? fileManager.removeItem(at: previous)
        }
        observedChangeCount = pasteboard.changeCount
        startMonitoring()
    }

    func discard(_ directory: URL) {
        if activeDirectory?.standardizedFileURL == directory.standardizedFileURL {
            stopMonitoring()
            activeDirectory = nil
        }
        try? fileManager.removeItem(at: directory)
    }

    private func referencedDirectories() -> Set<URL> {
        let urls = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        let rootPath = root.standardizedFileURL.path
        var result = Set<URL>()
        for url in urls {
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let relative = path.dropFirst(rootPath.count + 1)
            guard let component = relative.split(separator: "/").first else { continue }
            result.insert(root.appendingPathComponent(String(component), isDirectory: true).standardizedFileURL)
        }
        return result
    }

    private func startMonitoring() {
        stopMonitoring()
        let timer = Timer(timeInterval: 1.0, target: self, selector: #selector(checkPasteboard), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func checkPasteboard() {
        guard let directory = activeDirectory else {
            stopMonitoring()
            return
        }
        guard pasteboard.changeCount != observedChangeCount else { return }
        stopMonitoring()
        activeDirectory = nil
        try? fileManager.removeItem(at: directory)
    }
}

/// Serializes archive exports so the bundled 7-Zip engine never runs two
/// clipboard copies or file-promise writes at the same time.
enum ArchiveFileExport {
    static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Ez.ArchiveFileExport"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static func extractWithPassword(
        archiveURL: URL,
        entries: [String],
        destination: URL,
        password: @escaping () -> String?,
        prompt: @escaping () -> String?,
        progress: ((Double?) -> Void)? = nil,
        completion: @escaping (Result<String?, Error>) -> Void
    ) {
        queue.addOperation {
            var currentPassword = password()
            while true {
                do {
                    _ = try ArchiveEngine.shared.extract(
                        archiveURL: archiveURL,
                        entries: entries,
                        destination: destination,
                        password: currentPassword,
                        progress: progress
                    )
                    DispatchQueue.main.async {
                        completion(.success(currentPassword))
                    }
                    return
                } catch ArchiveEngineError.passwordRequired {
                    let semaphore = DispatchSemaphore(value: 0)
                    var enteredPassword: String?
                    DispatchQueue.main.async {
                        enteredPassword = prompt()
                        semaphore.signal()
                    }
                    semaphore.wait()
                    guard let enteredPassword, !enteredPassword.isEmpty else {
                        DispatchQueue.main.async {
                            completion(.failure(ArchiveEngineError.cancelled))
                        }
                        return
                    }
                    currentPassword = enteredPassword
                } catch {
                    DispatchQueue.main.async {
                        completion(.failure(error))
                    }
                    return
                }
            }
        }
    }

    static func writePromiseItem(
        archiveURL: URL,
        item: ArchiveExportItem,
        password: @escaping () -> String?,
        prompt: @escaping () -> String?,
        destination: URL,
        completion: @escaping (Error?) -> Void
    ) {
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ez-Drag-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        } catch {
            completion(error)
            return
        }

        extractWithPassword(
            archiveURL: archiveURL,
            entries: [item.path],
            destination: workDirectory,
            password: password,
            prompt: prompt,
            completion: { result in
                defer {
                    try? FileManager.default.removeItem(at: workDirectory)
                }
                switch result {
                case .failure(let error):
                    completion(error)
                case .success:
                    let extracted = workDirectory.appendingPathComponent(item.path)
                    guard FileManager.default.fileExists(atPath: extracted.path) else {
                        completion(ArchiveEngineError.failed("找不到解压出来的内容。"))
                        return
                    }
                    do {
                        if FileManager.default.fileExists(atPath: destination.path) {
                            try FileManager.default.removeItem(at: destination)
                        }
                        try FileManager.default.moveItem(at: extracted, to: destination)
                        completion(nil)
                    } catch {
                        completion(error)
                    }
                }
            }
        )
    }
}
