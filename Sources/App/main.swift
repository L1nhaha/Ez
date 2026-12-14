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

    return false
}

if !runDiagnosticsIfRequested() {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
