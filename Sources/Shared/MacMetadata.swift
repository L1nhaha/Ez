import Foundation

/// macOS metadata that is meaningless (or actively annoying) on Windows.
enum MacMetadata {
    private static let directoryNames: Set<String> = [
        "__macosx",
        ".spotlight-v100",
        ".trashes",
        ".fseventsd",
        ".temporaryitems",
        ".documentrevisions-v100",
        ".mobilebackups"
    ]

    private static let fileNames: Set<String> = [
        ".ds_store",
        ".apdisk",
        ".volumeicon.icns",
        ".com.apple.timemachine.donotpresent"
    ]

    static let exclusionPatterns: [String] = [
        ".DS_Store",
        ".ds_store",
        "__MACOSX",
        "__macosx",
        "._*",
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd",
        ".TemporaryItems",
        ".DocumentRevisions-V100",
        ".com.apple.timemachine.donotpresent"
    ]

    static var exclusionArguments: [String] {
        exclusionPatterns.map { "-xr!\($0)" }
    }

    static func isMetadata(_ path: String) -> Bool {
        let components = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { $0.lowercased() }

        for component in components {
            if directoryNames.contains(component) { return true }
            if component.hasPrefix("._") { return true }
        }

        guard let last = components.last else { return false }
        return fileNames.contains(last)
    }
}
