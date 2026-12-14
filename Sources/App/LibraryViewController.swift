import AppKit

struct LibraryArchive {
    let url: URL
    let size: Int64
    let modified: Date?
    let format: ArchiveFormat?
}

final class LibraryViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onOpenArchive: ((URL) -> Void)?
    var onOpenPanel: (() -> Void)?

    private(set) var folderURL: URL?
    private let titleLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let emptyView = NSView()
    private var archives: [LibraryArchive] = []

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 21, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.font = .systemFont(ofSize: 12)
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .right

        header.addSubview(titleLabel)
        header.addSubview(pathLabel)
        header.addSubview(countLabel)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            header.heightAnchor.constraint(equalToConstant: 50),
            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleLabel.topAnchor.constraint(equalTo: header.topAnchor),
            pathLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            pathLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            pathLabel.trailingAnchor.constraint(lessThanOrEqualTo: countLabel.leadingAnchor, constant: -12),
            countLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            countLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor)
        ])

        configureTable()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
        ])

        emptyView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyView)
        NSLayoutConstraint.activate([
            emptyView.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyView.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            emptyView.widthAnchor.constraint(lessThanOrEqualToConstant: 440)
        ])

        let icon = UI.imageView(UI.symbol("tray", size: 38), size: 48)
        icon.contentTintColor = .tertiaryLabelColor
        let emptyTitle = UI.label("这个文件夹里还没有压缩包", font: .systemFont(ofSize: 16, weight: .medium), alignment: .center)
        let emptySubtitle = UI.label("点击工具栏中的“打开”，或把压缩包拖入窗口。", font: .systemFont(ofSize: 12), color: .secondaryLabelColor, alignment: .center, maximumLines: 2)
        let openButton = NSButton(title: "打开压缩包…", target: self, action: #selector(openTapped))
        openButton.bezelStyle = .rounded

        let stack = NSStackView(views: [icon, emptyTitle, emptySubtitle, openButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.setCustomSpacing(14, after: emptySubtitle)
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyView.addSubview(stack)
        stack.pinEdges(to: emptyView)
    }

    private func configureTable() {
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "名称"
        nameColumn.width = 430
        nameColumn.minWidth = 220
        nameColumn.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)

        let sizeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeColumn.title = "大小"
        sizeColumn.width = 100
        sizeColumn.minWidth = 70
        sizeColumn.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: false)

        let modifiedColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("modified"))
        modifiedColumn.title = "修改日期"
        modifiedColumn.width = 160
        modifiedColumn.minWidth = 120
        modifiedColumn.sortDescriptorPrototype = NSSortDescriptor(key: "modified", ascending: false)

        let kindColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("kind"))
        kindColumn.title = "类型"
        kindColumn.width = 90
        kindColumn.minWidth = 60

        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(sizeColumn)
        tableView.addTableColumn(modifiedColumn)
        tableView.addTableColumn(kindColumn)
        tableView.rowHeight = 34
        tableView.style = .inset
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(doubleClicked)
        tableView.sortDescriptors = [nameColumn.sortDescriptorPrototype!]
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    }

    func show(folder: URL) {
        folderURL = folder
        titleLabel.stringValue = UserFolderName.displayName(for: folder)
        pathLabel.stringValue = folder.path
        reload()
    }

    func reload() {
        guard let folderURL else { return }
        let descriptor = tableView.sortDescriptors.first
        let sortKey = descriptor?.key ?? "name"
        let ascending = descriptor?.ascending ?? true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )) ?? []

            var items: [LibraryArchive] = []
            for url in urls {
                guard ArchiveFormat.isArchive(url) else { continue }
                let values = try? url.resourceValues(forKeys: Set(keys))
                items.append(LibraryArchive(
                    url: url,
                    size: Int64(values?.fileSize ?? 0),
                    modified: values?.contentModificationDate,
                    format: ArchiveFormat.detect(url)
                ))
            }

            items.sort { lhs, rhs in
                let result: ComparisonResult
                switch sortKey {
                case "size":
                    result = lhs.size == rhs.size ? lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) : (lhs.size < rhs.size ? .orderedAscending : .orderedDescending)
                case "modified":
                    let l = lhs.modified ?? .distantPast
                    let r = rhs.modified ?? .distantPast
                    result = l == r ? lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) : (l < r ? .orderedAscending : .orderedDescending)
                default:
                    result = lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent)
                }
                return ascending ? result == .orderedAscending : result == .orderedDescending
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.archives = items
                self.countLabel.stringValue = items.isEmpty ? "" : "\(items.count) 个压缩包"
                self.emptyView.isHidden = !items.isEmpty
                self.tableView.reloadData()
            }
        }
    }

    func select(url: URL) {
        guard let index = archives.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { return }
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        tableView.scrollRowToVisible(index)
    }

    @objc private func openTapped() {
        onOpenPanel?()
    }

    @objc private func doubleClicked() {
        let row = tableView.clickedRow
        guard row >= 0, row < archives.count else { return }
        onOpenArchive?(archives[row].url)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { archives.count }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        reload()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < archives.count else { return nil }
        let item = archives[row]
        let identifier = NSUserInterfaceItemIdentifier("Library-\(tableColumn?.identifier.rawValue ?? "")")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? {
            let cell = NSTableCellView()
            cell.identifier = identifier
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingMiddle
            cell.textField = field
            cell.addSubview(field)
            if tableColumn?.identifier.rawValue == "name" {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                image.imageScaling = .scaleProportionallyUpOrDown
                image.widthAnchor.constraint(equalToConstant: 20).isActive = true
                image.heightAnchor.constraint(equalToConstant: 20).isActive = true
                cell.imageView = image
                cell.addSubview(image)
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8)
                ])
            } else {
                NSLayoutConstraint.activate([field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4)])
            }
            NSLayoutConstraint.activate([
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }()

        cell.textField?.font = .systemFont(ofSize: 13)
        switch tableColumn?.identifier.rawValue {
        case "name":
            cell.textField?.stringValue = item.url.lastPathComponent
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
        case "size":
            cell.textField?.stringValue = Formatting.bytes(item.size)
            cell.textField?.textColor = .secondaryLabelColor
            cell.textField?.alignment = .right
        case "modified":
            cell.textField?.stringValue = Formatting.date(item.modified)
            cell.textField?.textColor = .secondaryLabelColor
        case "kind":
            cell.textField?.stringValue = item.format?.displayName ?? "压缩包"
            cell.textField?.textColor = .secondaryLabelColor
        default:
            break
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 34 }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // Double-click opens; a single selection is intentionally quiet.
    }
}
