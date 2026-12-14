import Foundation

final class ArchiveNode {
    let path: String
    let name: String
    let isDirectory: Bool
    var entry: ArchiveEntry?
    weak var parent: ArchiveNode?
    var children: [ArchiveNode] = []
    var isVisible = true

    init(path: String, name: String, isDirectory: Bool, entry: ArchiveEntry?) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.entry = entry
    }

    var totalSize: Int64 {
        if !isDirectory {
            return entry?.size ?? 0
        }
        return children.reduce(into: 0) { $0 += $1.totalSize }
    }

    var totalPackedSize: Int64 {
        if !isDirectory {
            return entry?.packedSize ?? 0
        }
        return children.reduce(into: 0) { $0 += $1.totalPackedSize }
    }

    var displaySize: Int64 {
        isDirectory ? totalSize : (entry?.size ?? 0)
    }

    var displayPackedSize: Int64 {
        isDirectory ? totalPackedSize : (entry?.packedSize ?? 0)
    }

    var method: String {
        if isDirectory { return "文件夹" }
        return entry?.method ?? "—"
    }

    var modified: Date? {
        entry?.modified
    }

    var isEncrypted: Bool {
        if isDirectory {
            return children.contains(where: \.isEncrypted)
        }
        return entry?.encrypted ?? false
    }

    static func buildTree(from entries: [ArchiveEntry]) -> [ArchiveNode] {
        var nodesByPath: [String: ArchiveNode] = [:]
        var roots: [ArchiveNode] = []

        let sortedEntries = entries.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }

        for entry in sortedEntries {
            let components = entry.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard !components.isEmpty else { continue }
            var currentPath = ""

            for (index, component) in components.enumerated() {
                currentPath = currentPath.isEmpty ? component : currentPath + "/" + component
                let isLast = index == components.count - 1
                let node: ArchiveNode

                if let existing = nodesByPath[currentPath] {
                    node = existing
                    if isLast {
                        node.entry = entry
                    }
                } else {
                    node = ArchiveNode(
                        path: currentPath,
                        name: component,
                        isDirectory: isLast ? entry.isDirectory : true,
                        entry: isLast ? entry : nil
                    )
                    nodesByPath[currentPath] = node

                    if index == 0 {
                        roots.append(node)
                    } else {
                        let parentPath = components.prefix(index).joined(separator: "/")
                        if let parent = nodesByPath[parentPath] {
                            node.parent = parent
                            parent.children.append(node)
                        }
                    }
                }
            }
        }

        return sortedTree(roots, key: .name, ascending: true)
    }

    @discardableResult
    static func sortedTree(_ nodes: [ArchiveNode], key: SortKey, ascending: Bool) -> [ArchiveNode] {
        let sorted = sortedChildren(nodes, key: key, ascending: ascending)
        for node in sorted {
            node.children = sortedTree(node.children, key: key, ascending: ascending)
        }
        return sorted
    }

    private static func sortedChildren(_ nodes: [ArchiveNode], key: SortKey, ascending: Bool) -> [ArchiveNode] {
        nodes.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let result: ComparisonResult
            switch key {
            case .name:
                result = lhs.name.localizedStandardCompare(rhs.name)
            case .size:
                result = lhs.displaySize == rhs.displaySize
                    ? lhs.name.localizedStandardCompare(rhs.name)
                    : (lhs.displaySize < rhs.displaySize ? .orderedAscending : .orderedDescending)
            case .date:
                let l = lhs.modified ?? .distantPast
                let r = rhs.modified ?? .distantPast
                result = l == r ? lhs.name.localizedStandardCompare(rhs.name) : (l < r ? .orderedAscending : .orderedDescending)
            case .method:
                result = lhs.method.localizedStandardCompare(rhs.method)
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }

    func applyFilter(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            isVisible = true
            for child in children { _ = child.applyFilter(trimmed) }
            return true
        }

        let selfMatches = name.localizedCaseInsensitiveContains(trimmed)
            || path.localizedCaseInsensitiveContains(trimmed)
        if isDirectory && selfMatches {
            isVisible = true
            for child in children { _ = child.applyFilter("") }
            return true
        }

        var childVisible = false
        for child in children where child.applyFilter(trimmed) {
            childVisible = true
        }
        isVisible = selfMatches || childVisible
        return isVisible
    }

    func visibleChildren() -> [ArchiveNode] {
        children.filter(\.isVisible)
    }

    func descendantPaths() -> [String] {
        var result: [String] = [path]
        for child in children {
            result.append(contentsOf: child.descendantPaths())
        }
        return result
    }
}

enum SortKey {
    case name
    case size
    case date
    case method
}
