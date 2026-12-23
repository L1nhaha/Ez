import AppKit

final class ContentViewController: NSViewController {
    var onOpenArchivePanel: (() -> Void)?
    var onNewArchive: (() -> Void)?
    var onEnableFinder: (() -> Void)?
    var onRevealArchive: ((URL) -> Void)?
    var onExtractRequest: ((BrowserExtractionRequest) -> Void)?
    var onError: ((String) -> Void)?
    var onArchiveLoaded: ((ArchiveSnapshot) -> Void)?
    var onDropFiles: (([URL]) -> Void)?
    var onStateChange: (() -> Void)?

    let welcome = WelcomeViewController()
    let library = LibraryViewController()
    let browser = ArchiveBrowserViewController()
    private(set) var currentMode: Mode = .welcome
    private(set) var libraryFolderURL: URL?

    enum Mode {
        case welcome
        case library
        case archive
    }

    override func loadView() {
        let dropView = DropFilesView()
        dropView.onDrop = { [weak self] urls in self?.onDropFiles?(urls) }
        view = dropView

        addChild(welcome)
        addChild(library)
        addChild(browser)

        for child in [welcome.view, library.view, browser.view] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
            child.pinEdges(to: view)
        }

        welcome.onOpenArchive = { [weak self] in self?.onOpenArchivePanel?() }
        welcome.onNewArchive = { [weak self] in self?.onNewArchive?() }
        welcome.onEnableFinder = { [weak self] in self?.onEnableFinder?() }
        welcome.onDropFiles = { [weak self] urls in self?.onDropFiles?(urls) }

        library.onOpenArchive = { [weak self] url in
            self?.parentWindowController?.requestOpenArchive(url: url)
        }
        library.onOpenPanel = { [weak self] in self?.onOpenArchivePanel?() }

        browser.onExtract = { [weak self] request in self?.onExtractRequest?(request) }
        browser.onRevealArchive = { [weak self] url in self?.onRevealArchive?(url) }
        browser.onError = { [weak self] message in self?.onError?(message) }
        browser.onDropFiles = { [weak self] urls in self?.onDropFiles?(urls) }
        browser.onArchiveLoaded = { [weak self] snapshot in
            guard let self, self.currentMode == .archive else { return }
            self.showOnly(self.browser.view)
            self.onArchiveLoaded?(snapshot)
            self.onStateChange?()
        }
        browser.onStateChange = { [weak self] in self?.onStateChange?() }

        showWelcome()
    }

    private var parentWindowController: MainWindowController? {
        view.window?.windowController as? MainWindowController
    }

    var currentSnapshot: ArchiveSnapshot? { hasArchive ? browser.snapshot : nil }
    var rootArchiveURL: URL? { hasArchive ? browser.rootArchiveURL : nil }
    var currentArchiveURL: URL? { currentMode == .archive ? browser.rootArchiveURL : nil }
    var hasArchiveRequest: Bool { currentMode == .archive && browser.archiveURL != nil }
    var hasArchive: Bool { currentMode == .archive && browser.hasArchive }
    var canQuickLook: Bool { hasArchive && browser.canQuickLook }
    var selectedArchiveRequest: BrowserExtractionRequest? { hasArchive ? browser.extractionRequest(all: false) : nil }
    var allArchiveRequest: BrowserExtractionRequest? { hasArchive ? browser.extractionRequest(all: true) : nil }

    func showWelcome() {
        currentMode = .welcome
        showOnly(welcome.view)
        onStateChange?()
    }

    func showLibrary(folder: URL) {
        currentMode = .library
        libraryFolderURL = folder
        library.show(folder: folder)
        showOnly(library.view)
        onStateChange?()
    }

    func openArchive(url: URL, password: String? = nil) {
        currentMode = .archive
        showOnly(browser.view)
        browser.open(url: url, password: password)
        onStateChange?()
    }

    func reloadArchive() {
        browser.reloadArchive()
    }

    func setSearchQuery(_ query: String) {
        browser.setSearchQuery(query)
    }

    func quickLook() {
        browser.quickLookSelection()
    }

    @discardableResult
    func openNestedArchive(atPath path: String) -> Bool {
        guard hasArchive else { return false }
        return browser.openNestedArchive(atPath: path)
    }

    private func showOnly(_ visible: NSView) {
        for child in [welcome.view, library.view, browser.view] {
            child.isHidden = child !== visible
        }
    }
}
