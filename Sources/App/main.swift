import AppKit

AppSettings.registerDefaults()

// Small headless diagnostics used by the build/verification scripts. They never
// start the GUI and are intentionally undocumented for normal users.
private func runDiagnosticsIfRequested() -> Bool {
    let arguments = CommandLine.arguments
    let engine = ArchiveEngine.shared

    if let index = arguments.firstIndex(of: "--legacy-zip"), index + 1 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        do {
            try WindowsZip.rewriteLegacy(at: archive)
            print("OK \(archive.path)")
            exit(0)
        } catch {
            fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if let index = arguments.firstIndex(of: "--scan-windows"), index + 1 < arguments.count {
        let path = URL(fileURLWithPath: arguments[index + 1])
        let issues = WindowsZip.scan([path])
        print("issues=\(issues.count)")
        for issue in issues.prefix(50) { print(issue) }
        exit(0)
    }

    if let index = arguments.firstIndex(of: "--list"), index + 1 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        do {
            let snapshot = try engine.list(archiveURL: archive)
            print("format=\(snapshot.format.rawValue) entries=\(snapshot.entries.count) total=\(snapshot.totalSize)")
            for entry in snapshot.entries {
                print("\(entry.isDirectory ? "D" : "F")\t\(entry.size)\t\(entry.packedSize)\t\(entry.path)")
            }
            exit(0)
        } catch {
            fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if let index = arguments.firstIndex(of: "--test"), index + 1 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        do {
            try engine.test(archiveURL: archive)
            print("OK")
            exit(0)
        } catch {
            fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if let index = arguments.firstIndex(of: "--extract"), index + 2 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        let destination = URL(fileURLWithPath: arguments[index + 2], isDirectory: true)
        let entries = Array(arguments.dropFirst(index + 3))
        do {
            _ = try engine.extract(archiveURL: archive, entries: entries, destination: destination)
            print("OK \(destination.path)")
            exit(0)
        } catch {
            fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if let index = arguments.firstIndex(of: "--export-entry"), index + 3 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        let entryPath = arguments[index + 2]
        let destination = URL(fileURLWithPath: arguments[index + 3])
        let item = ArchiveExportItem(
            path: entryPath,
            name: (entryPath as NSString).lastPathComponent,
            isDirectory: false
        )
        ArchiveFileExport.writePromiseItem(
            archiveURL: archive,
            item: item,
            password: { nil },
            prompt: { nil },
            destination: destination,
            completion: { error in
                if let error {
                    fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
                    exit(2)
                }
                print("OK \(destination.path)")
                exit(0)
            }
        )
        RunLoop.main.run()
    }

    if let index = arguments.firstIndex(of: "--export-entry-password"), index + 4 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        let entryPath = arguments[index + 2]
        let destination = URL(fileURLWithPath: arguments[index + 3])
        let password = arguments[index + 4]
        let item = ArchiveExportItem(
            path: entryPath,
            name: (entryPath as NSString).lastPathComponent,
            isDirectory: false
        )
        ArchiveFileExport.writePromiseItem(
            archiveURL: archive,
            item: item,
            password: { nil },
            prompt: { password },
            destination: destination,
            completion: { error in
                if let error {
                    fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
                    exit(2)
                }
                print("OK \(destination.path)")
                exit(0)
            }
        )
        RunLoop.main.run()
    }

    if let index = arguments.firstIndex(of: "--test-clipboard"), index + 2 < arguments.count {
        let archive = URL(fileURLWithPath: arguments[index + 1])
        let entryPath = arguments[index + 2]
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ez-Clipboard-Diagnostic-\(UUID().uuidString)", isDirectory: true)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("EzDiagnostic-\(UUID().uuidString)"))
        let staging = ClipboardStaging(pasteboard: pasteboard, root: root)
        let directory: URL
        do {
            directory = try staging.makeDirectory()
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            exit(2)
        }
        ArchiveFileExport.extractWithPassword(
            archiveURL: archive,
            entries: [entryPath],
            destination: directory,
            password: { nil },
            prompt: { nil },
            completion: { result in
                defer { try? FileManager.default.removeItem(at: root) }
                switch result {
                case .failure(let error):
                    fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
                    exit(2)
                case .success:
                    let fileURL = directory.appendingPathComponent(entryPath)
                    guard FileManager.default.fileExists(atPath: fileURL.path) else {
                        fputs("ERROR: exported file missing\n", stderr)
                        exit(2)
                    }
                    pasteboard.clearContents()
                    guard pasteboard.writeObjects([fileURL as NSURL]) else {
                        fputs("ERROR: could not write file URL\n", stderr)
                        exit(2)
                    }
                    staging.adopt(directory)
                    let urls = (pasteboard.readObjects(
                        forClasses: [NSURL.self],
                        options: [.urlReadingFileURLsOnly: true]
                    ) as? [URL]) ?? []
                    guard urls.count == 1,
                          urls[0].standardizedFileURL == fileURL.standardizedFileURL else {
                        fputs("ERROR: clipboard did not return the exported file URL\n", stderr)
                        exit(2)
                    }
                    pasteboard.clearContents()
                    pasteboard.setString("replacement", forType: .string)
                    RunLoop.main.run(until: Date().addingTimeInterval(1.3))
                    guard !FileManager.default.fileExists(atPath: directory.path) else {
                        fputs("ERROR: clipboard staging was not cleaned after replacement\n", stderr)
                        exit(2)
                    }
                    print("OK \(fileURL.path)")
                    exit(0)
                }
            }
        )
        RunLoop.main.run()
    }

    if arguments.contains("--test-temp-archive") {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ez-TempLease-Diagnostic-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileURL = directory.appendingPathComponent("inner.zip")
            try Data("test".utf8).write(to: fileURL)
            let temporary = ArchiveTemporaryArchive(directory: directory, fileURL: fileURL)
            temporary.retain()
            temporary.releaseFromUI()
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                fputs("ERROR: leased temporary archive was removed too early\n", stderr)
                exit(2)
            }
            temporary.release()
            guard !FileManager.default.fileExists(atPath: directory.path) else {
                fputs("ERROR: released temporary archive was not cleaned\n", stderr)
                exit(2)
            }
            print("OK")
            exit(0)
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if let index = arguments.firstIndex(of: "--compress"), index + 3 < arguments.count {
        let rawFormat = arguments[index + 1]
        let format = ArchiveFormat(rawValue: rawFormat) ?? (rawFormat == "7z" ? .sevenZip : .zip)
        let destination = URL(fileURLWithPath: arguments[index + 2])
        let sources = arguments.dropFirst(index + 3).map { URL(fileURLWithPath: $0) }
        do {
            _ = try engine.compress(sources: sources, destination: destination, format: format, level: 5, legacyWindowsZip: AppSettings.defaultLegacyWindowsZip)
            print("OK \(destination.path)")
            exit(0)
        } catch {
            fputs("ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)\n", stderr)
            exit(2)
        }
    }

    if arguments.contains("--double-click-status") {
        for line in ArchiveDefaultHandler.statusLines() {
            print(line)
        }
        exit(0)
    }

    if let index = arguments.firstIndex(of: "--set-double-click"), index + 1 < arguments.count {
        let value = arguments[index + 1]
        let completion: (ArchiveDefaultHandler.Result) -> Void = { result in
            print("changed=\(result.changed.count) skipped=\(result.skipped.count) failures=\(result.failures.count)")
            for failure in result.failures { print("FAIL \(failure)") }
            exit(result.failures.isEmpty ? 0 : 2)
        }
        switch value {
        case "preview":
            ArchiveDefaultHandler.applyPreviewDefault(completion: completion)
        case "system":
            ArchiveDefaultHandler.restoreSystemDefault(completion: completion)
        default:
            fputs("usage: --set-double-click preview|system\n", stderr)
            exit(2)
        }
        dispatchMain()
    }

    return false
}

if !runDiagnosticsIfRequested() {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
