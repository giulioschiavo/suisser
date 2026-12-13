import AppKit

final class History: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 500),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let table = NSTableView()
    let search = NSSearchField()
    let info = NSTextField(labelWithString: "")
    var rows: [[String]] = []
    var filtered: [[String]] = []
    var copy: NSButton!
    var open: NSButton!
    override init() {
        super.init()
        window.title = SG("Storico invii", "Transfer history")
        window.minSize = NSSize(width: 760, height: 350)
        window.isReleasedWhenClosed = false
        window.center()
        let root = window.contentView!
        search.frame = NSRect(x: 20, y: 450, width: 660, height: 28)
        search.placeholderString = SG("Cerca file, data o link", "Search files, dates, or links")
        search.delegate = self
        search.target = self
        search.action = #selector(searchChanged)
        search.sendsSearchStringImmediately = true
        search.autoresizingMask = [.width, .minYMargin]
        root.addSubview(search)
        let refresh = NSButton(title: SG("Aggiorna", "Refresh"), target: self, action: #selector(load))
        refresh.frame = NSRect(x: 900, y: 448, width: 120, height: 32)
        refresh.bezelStyle = .rounded
        refresh.autoresizingMask = [.minXMargin, .minYMargin]
        root.addSubview(refresh)
        let scroll = NSScrollView(frame: NSRect(x: 20, y: 68, width: 1000, height: 364))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder
        table.usesAlternatingRowBackgroundColors = false
        table.style = .inset
        table.rowHeight = 38
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openLink)
        let titles = [SG("Data e ora", "Date and time"), SG("File / cartella", "File / folder"), "Link", SG("Scadenza", "Expiry"), SG("Stato", "Status")]
        let widths: [CGFloat] = [155, 235, 240, 150, 260]
        for index in 0..<5 {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            column.title = titles[index]
            column.width = widths[index]
            column.minWidth = 90
            column.sortDescriptorPrototype = NSSortDescriptor(key: String(index), ascending: true)
            table.addTableColumn(column)
        }
        scroll.documentView = table
        root.addSubview(scroll)
        copy = NSButton(title: SG("Copia link", "Copy link"), target: self, action: #selector(copyLink))
        open = NSButton(title: SG("Apri link", "Open link"), target: self, action: #selector(openLink))
        let csv = NSButton(title: SG("Apri CSV", "Open CSV"), target: self, action: #selector(openCSV))
        for (index, button) in [copy!, open!, csv].enumerated() {
            button.bezelStyle = .rounded
            button.frame = NSRect(x: 20 + CGFloat(index) * 130, y: 20, width: 120, height: 32)
            button.autoresizingMask = [.maxYMargin]
            root.addSubview(button)
        }
        info.frame = NSRect(x: 430, y: 25, width: 590, height: 22)
        info.alignment = .right
        info.textColor = .secondaryLabelColor
        info.autoresizingMask = [.width]
        root.addSubview(info)
        copy.isEnabled = false
        open.isEnabled = false
    }
    func show() { window.makeKeyAndOrderFront(nil); load() }
    @objc func closeWindow() { window.close() }
    @objc func load() {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: suisserPython() ?? "/usr/bin/false")
        process.environment = ProcessInfo.processInfo.environment.merging(["PYTHONDONTWRITEBYTECODE": "1"]) { _, new in new }
        process.arguments = [Bundle.main.resourcePath! + "/app_history.py"]
        process.standardOutput = output
        process.standardError = errors
        do { try process.run() } catch { info.stringValue = SG("Impossibile leggere lo storico", "Unable to read transfer history"); return }
        DispatchQueue.global().async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let parsed = try? JSONSerialization.jsonObject(with: data) as? [[String]]
            DispatchQueue.main.async {
                if let parsed = parsed, process.terminationStatus == 0 {
                    self.rows = parsed
                    self.applyFilter()
                } else { self.info.stringValue = SG("Impossibile leggere il CSV", "Unable to read the CSV") }
            }
        }
    }
    func controlTextDidChange(_ obj: Notification) { applyFilter() }
    @objc func searchChanged() { applyFilter() }
    func applyFilter() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        filtered = rows.filter { query.isEmpty || $0.joined(separator: " ").localizedCaseInsensitiveContains(query) }
        if let descriptor = table.sortDescriptors.first, let key = descriptor.key, let index = Int(key) {
            filtered.sort { descriptor.ascending ? $0[index] < $1[index] : $0[index] > $1[index] }
        }
        table.reloadData()
        info.stringValue = SG("\(filtered.count) di \(rows.count) trasferimenti · doppio clic per aprire", "\(filtered.count) of \(rows.count) transfers · double-click to open")
        tableSelectionDidChange(Notification(name: NSTableView.selectionDidChangeNotification))
    }
    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { applyFilter() }
    func tableViewSelectionDidChange(_ notification: Notification) { tableSelectionDidChange(notification) }
    func tableSelectionDidChange(_ notification: Notification) {
        let enabled = table.selectedRow >= 0 && table.selectedRow < filtered.count
        copy.isEnabled = enabled
        open.isEnabled = enabled
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let key = tableColumn?.identifier.rawValue, let index = Int(key), row < filtered.count else { return nil }
        let field = NSTextField(labelWithString: display(filtered[row][index], index: index))
        field.lineBreakMode = .byTruncatingMiddle
        field.toolTip = filtered[row][index]
        return field
    }
    func display(_ value: String, index: Int) -> String {
        if index == 4 { return SGText(value) }
        guard index == 0 || index == 3 else { return value }
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: value) else { return value }
        let format = DateFormatter()
        format.locale = Locale(identifier: sgItalian ? "it_IT" : "en_GB")
        format.dateFormat = "dd/MM/yyyy HH:mm"
        return format.string(from: date)
    }
    func chosenLink() -> String? {
        guard table.selectedRow >= 0, table.selectedRow < filtered.count else { return nil }
        let value = filtered[table.selectedRow][2]
        guard let url = URL(string: value), url.scheme == "https", ["www.swisstransfer.com", "swisstransfer.com"].contains(url.host ?? ""), url.path.hasPrefix("/d") else { return nil }
        return value
    }
    @objc func copyLink() {
        guard let value = chosenLink() else { return }
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(value, forType: .string)
        info.stringValue = copied ? SG("Link copiato negli appunti", "Link copied to clipboard") : SG("Copia non riuscita", "Copy failed")
    }
    @objc func openLink() {
        if let value = chosenLink(), let url = URL(string: value) { NSWorkspace.shared.open(url) }
    }
    @objc func openCSV() {
        NSWorkspace.shared.open(suisserDataURL.appendingPathComponent("Storico Trasferimenti.csv"))
    }
}

final class DropView: NSView {
    var receive: (([URL]) -> Void)?
    var dragging = false
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (dragging ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = dragging ? 2 : 1
        let pattern: [CGFloat] = [5, 4]
        path.setLineDash(pattern, count: pattern.count, phase: 0)
        path.stroke()
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dragging = true; needsDisplay = true; return .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { dragging = false; needsDisplay = true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        receive?(urls)
        dragging = false; needsDisplay = true
        return true
    }
}

final class StatusDropView: NSView {
    weak var button: NSStatusBarButton?
    var canReceive: (() -> Bool)?
    var receive: (([URL]) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        setAccessibilityLabel(SG("Suisser: trascina file o cartelle per preparare un invio", "Suisser: drop files or folders to prepare an upload"))
    }
    required init?(coder: NSCoder) { fatalError() }
    func urls(_ sender: NSDraggingInfo) -> [URL] {
        (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canReceive?() == true, !urls(sender).isEmpty else { return [] }
        button?.highlight(true)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        canReceive?() == true && !urls(sender).isEmpty ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { button?.highlight(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { canReceive?() == true && !urls(sender).isEmpty }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        button?.highlight(false)
        let files = urls(sender)
        guard canReceive?() == true, !files.isEmpty else { return false }
        receive?(files)
        return true
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { button?.highlight(false) }
    override func mouseDown(with event: NSEvent) { button?.performClick(nil) }
    override func rightMouseDown(with event: NSEvent) { button?.performClick(nil) }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var files: [URL] = []
    var worker: Process?
    var input: Pipe?
    var completed = false
    var cancellationRequested = false
    var link = ""
    var archive: History?
    var statusItem: NSStatusItem!
    var downloader: Download?
    var uploadBadge = ""
    var downloadBadge = ""
    let selected = NSTextField(wrappingLabelWithString: SG("Trascina qui file e cartelle, oppure scegli cosa inviare.", "Drag files and folders here, or choose what to send."))
    let state = NSTextField(labelWithString: SG("Pronto per un nuovo invio", "Ready for a new transfer"))
    let percent = NSTextField(labelWithString: "—")
    let detail = NSTextField(labelWithString: SG("15 giorni · massimo 250 download", "15 days · up to 250 downloads"))
    let bar = NSProgressIndicator()
    var send: NSButton!
    var cancel: NSButton!
    var copy: NSButton!
    var chooseFiles: NSButton!
    var chooseFolders: NSButton!
    var downloadsButton: NSButton!
    var checkingUpdates = false
    var preferences: Preferences?
    var automaticUpdateTimer: Timer?
    var availableUpdateVersion: String?
    let senderLabel = NSTextField(labelWithString: "")
    var downloadsMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(windowOpened(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosed(_:)), name: NSWindow.willCloseNotification, object: nil)
        if let url = Bundle.main.url(forResource: "SuisserDock", withExtension: "png"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.title = ""
            button.imagePosition = .imageOnly
            button.image = Bundle.main.url(forResource: "SuisserTemplate", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
                ?? NSImage(systemSymbolName: "paperplane", accessibilityDescription: "Suisser")
            button.image?.size = NSSize(width: 18, height: 18)
            button.image?.isTemplate = true
            button.toolTip = SG("Suisser — trascina qui file o cartelle; clic per aprire il menu", "Suisser — drop files or folders here; click to open the menu")
            let drop = StatusDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.button = button
            drop.canReceive = { [weak self] in self?.worker == nil }
            drop.receive = { [weak self] urls in
                self?.setFiles(urls)
                self?.showUpload()
            }
            button.addSubview(drop)
        }
        let statusMenu = NSMenu()
        for (title, action) in [(SG("Invia file…", "Send files…"), #selector(showUpload)), (SG("Download…", "Downloads…"), #selector(showDownload)), (SG("Storico trasferimenti…", "Transfer history…"), #selector(history))] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            if action == #selector(showDownload) { downloadsMenuItem = entry }
            statusMenu.addItem(entry)
        }
        statusMenu.addItem(.separator())
        addTools(to: statusMenu)
        statusMenu.addItem(.separator())
        statusMenu.addItem(withTitle: SG("Esci da Suisser", "Quit Suisser"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = statusMenu
        let menu = NSMenu()
        let item = NSMenuItem()
        menu.addItem(item)
        let appMenu = NSMenu()
        addTools(to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: SG("Esci da Suisser", "Quit Suisser"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = appMenu
        let transfersItem = NSMenuItem(title: SG("Trasferimenti", "Transfers"), action: nil, keyEquivalent: "")
        let transfers = NSMenu(title: SG("Trasferimenti", "Transfers"))
        for (title, action, key) in [(SG("Invia", "Send"), #selector(showUpload), "1"), (SG("Download", "Downloads"), #selector(showDownload), "2"), (SG("Storico", "History"), #selector(history), "3")] {
            let command = NSMenuItem(title: title, action: action, keyEquivalent: key)
            command.target = self
            transfers.addItem(command)
        }
        transfers.addItem(.separator())
        transfers.addItem(withTitle: SG("Chiudi finestra", "Close window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        transfersItem.submenu = transfers
        menu.addItem(transfersItem)
        let editItem = NSMenuItem(title: SG("Modifica", "Edit"), action: nil, keyEquivalent: "")
        let edit = NSMenu(title: SG("Modifica", "Edit"))
        edit.addItem(withTitle: SG("Annulla", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: SG("Taglia", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: SG("Copia", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: SG("Incolla", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: SG("Seleziona tutto", "Select all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = SG("Invia", "Send")
        window.minSize = NSSize(width: 720, height: 540)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 720, height: 540))
        window.contentView = root
        let title = NSTextField(labelWithString: SG("Invia file", "Send files"))
        title.font = .systemFont(ofSize: 26, weight: .semibold)
        title.frame = NSRect(x: 28, y: 470, width: 350, height: 34)
        title.autoresizingMask = [.minYMargin]
        root.addSubview(title)
        let sender = senderLabel
        updateSenderLabel()
        sender.textColor = .secondaryLabelColor
        sender.font = .systemFont(ofSize: 13)
        sender.frame = NSRect(x: 28, y: 440, width: 664, height: 22)
        sender.autoresizingMask = [.width, .minYMargin]
        root.addSubview(sender)
        downloadsButton = button(SG("Download", "Downloads"), #selector(showDownload), 430, 470, 130)
        downloadsButton.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        downloadsButton.imagePosition = .imageLeading
        downloadsButton.autoresizingMask = [.minXMargin, .minYMargin]
        let archiveButton = button(SG("Storico", "History"), #selector(history), 574, 470, 118)
        archiveButton.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
        archiveButton.imagePosition = .imageLeading
        archiveButton.autoresizingMask = [.minXMargin, .minYMargin]
        let zone = DropView(frame: NSRect(x: 28, y: 212, width: 664, height: 204))
        zone.autoresizingMask = [.width, .height]
        zone.receive = { [weak self] urls in self?.setFiles(urls) }
        root.addSubview(zone)
        let symbol = NSImageView(frame: NSRect(x: 310, y: 142, width: 44, height: 44))
        symbol.image = NSImage(systemSymbolName: "arrow.up.document", accessibilityDescription: nil)
        symbol.imageScaling = .scaleProportionallyUpOrDown
        symbol.contentTintColor = .secondaryLabelColor
        symbol.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        zone.addSubview(symbol)
        selected.stringValue = SG("Trascina qui file o cartelle", "Drag files or folders here")
        selected.frame = NSRect(x: 24, y: 84, width: 616, height: 46)
        selected.font = .systemFont(ofSize: 16, weight: .medium)
        selected.alignment = .center
        selected.maximumNumberOfLines = 2
        selected.autoresizingMask = [.width, .minYMargin]
        zone.addSubview(selected)
        let hint = NSTextField(labelWithString: SG("Più elementi diventano un unico ZIP, con un solo link.", "Multiple items become a single ZIP with one link."))
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 24, y: 64, width: 616, height: 20)
        hint.alignment = .center
        hint.autoresizingMask = [.width, .minYMargin]
        zone.addSubview(hint)
        chooseFiles = NSButton(title: SG("Scegli file…", "Choose files…"), target: self, action: #selector(pickFiles))
        chooseFolders = NSButton(title: SG("Scegli cartelle…", "Choose folders…"), target: self, action: #selector(pickFolders))
        for (index, choice) in [chooseFiles!, chooseFolders!].enumerated() {
            choice.bezelStyle = .rounded
            choice.frame = NSRect(x: 182 + CGFloat(index) * 154, y: 20, width: 146, height: 32)
            choice.autoresizingMask = [.minXMargin, .maxXMargin]
            zone.addSubview(choice)
        }
        state.frame = NSRect(x: 28, y: 167, width: 550, height: 24)
        state.font = .systemFont(ofSize: 14, weight: .medium)
        state.lineBreakMode = .byTruncatingMiddle
        state.autoresizingMask = [.width]
        root.addSubview(state)
        percent.frame = NSRect(x: 584, y: 164, width: 108, height: 28)
        percent.alignment = .right
        percent.font = .monospacedDigitSystemFont(ofSize: 22, weight: .semibold)
        percent.autoresizingMask = [.minXMargin]
        root.addSubview(percent)
        bar.frame = NSRect(x: 28, y: 138, width: 664, height: 14)
        bar.style = .bar
        bar.minValue = 0
        bar.maxValue = 100
        bar.isIndeterminate = false
        bar.autoresizingMask = [.width]
        bar.setAccessibilityLabel(SG("Avanzamento del trasferimento", "Transfer progress"))
        root.addSubview(bar)
        detail.frame = NSRect(x: 28, y: 107, width: 664, height: 22)
        detail.textColor = .secondaryLabelColor
        detail.autoresizingMask = [.width]
        root.addSubview(detail)
        copy = button(SG("Copia link", "Copy link"), #selector(copyLink), 28, 40, 130)
        copy.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        copy.imagePosition = .imageLeading
        copy.isEnabled = false
        cancel = button(SG("Annulla invio", "Cancel upload"), #selector(cancelUpload), 404, 40, 140)
        cancel.autoresizingMask = [.minXMargin]
        cancel.isEnabled = false
        send = button(SG("Invia file", "Send files"), #selector(start), 558, 40, 134)
        send.autoresizingMask = [.minXMargin]
        send.keyEquivalent = "\r"
        send.isEnabled = false
        let backgroundLaunch = CommandLine.arguments.contains("--background")
        if backgroundLaunch {
            NSApp.setActivationPolicy(.accessory)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") && $0 != "--background" }
        if !args.isEmpty { setFiles(args.map { URL(fileURLWithPath: $0) }) }
        configureAutomaticUpdates()
    }

    func button(_ text: String, _ action: Selector, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> NSButton {
        let button = NSButton(title: text, target: self, action: action)
        button.bezelStyle = .rounded
        button.frame = NSRect(x: x, y: y, width: width, height: 32)
        window.contentView!.addSubview(button)
        return button
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        DispatchQueue.main.async { self.setFiles(filenames.map { URL(fileURLWithPath: $0) }) }
        sender.reply(toOpenOrPrint: .success)
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        DispatchQueue.main.async {
            for url in urls where url.scheme == "gs-swisstransfer" && url.host == "download" {
                if let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
                   Download.valid(value) {
                    self.ensureDownload()
                    self.downloader?.accept(value)
                }
            }
        }
    }
    func ensureDownload() {
        if downloader == nil {
            downloader = Download()
            downloader?.onProgress = { [weak self] text in self?.downloadBadge = text; self?.updateBadge() }
            downloader?.onActivityChange = { [weak self] count in
                self?.downloadsMenuItem?.title = count > 0 ? SG("Download (\(count) attivi)…", "Downloads (\(count) active)…") : SG("Download…", "Downloads…")
                self?.downloadsButton?.title = count > 0 ? SG("Download · \(count)", "Downloads · \(count)") : SG("Download", "Downloads")
            }
        }
    }
    @objc func showDownload() { ensureDownload(); downloader?.show() }
    func updateBadge() {
        let values = [uploadBadge, downloadBadge].filter { !$0.isEmpty }
        statusItem?.length = values.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
        statusItem?.button?.imagePosition = values.isEmpty ? .imageOnly : .imageLeading
        statusItem?.button?.title = values.isEmpty ? "" : " " + values.joined(separator: " ")
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let downloads = downloader, downloads.activeCount > 0 { downloads.show() }
        else { window.makeKeyAndOrderFront(nil) }
        return true
    }
    func setFiles(_ urls: [URL]) {
        guard worker == nil else { warning(SG("È già in corso un invio. Attendi o annullalo prima di cambiare selezione.", "A transfer is already in progress. Wait for it to finish or cancel it before changing the selection.")); return }
        files = urls.filter { $0.isFileURL }
        selected.stringValue = files.map { $0.lastPathComponent }.joined(separator: " · ")
        state.stringValue = files.count > 1 ? SG("\(files.count) elementi · verrà creato un unico ZIP", "\(files.count) items · a single ZIP will be created") : SG("Pronto per inviare", "Ready to send")
        percent.stringValue = "—"
        detail.stringValue = SG("15 giorni · massimo 250 download", "15 days · up to 250 downloads")
        bar.isIndeterminate = false
        bar.doubleValue = 0
        send.isEnabled = !files.isEmpty
        window.makeKeyAndOrderFront(nil)
    }
    func pick(directories: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !directories
        panel.canChooseDirectories = directories
        panel.allowsMultipleSelection = true
        panel.prompt = SG("Seleziona", "Select")
        if panel.runModal() == .OK { setFiles(panel.urls) }
    }
    @objc func pickFiles() { pick(directories: false) }
    @objc func pickFolders() { pick(directories: true) }
    @objc func start() {
        guard worker == nil, !files.isEmpty else { return }
        guard suisserPython() != nil else {
            warning(SG("Installa Python 3.9 o successivo prima di inviare file.", "Install Python 3.9 or later before uploading files.")); return
        }
        guard !senderEmail.isEmpty || configureSenderEmail() else { return }
        completed = false
        cancellationRequested = false
        uploadBadge = "↑…"
        updateBadge()
        link = ""
        copy.isEnabled = false
        send.isEnabled = false
        chooseFiles.isEnabled = false
        chooseFolders.isEnabled = false
        cancel.isEnabled = true
        state.stringValue = SG("Preparazione dell’invio…", "Preparing transfer…")
        percent.stringValue = "—"
        bar.isIndeterminate = true
        bar.startAnimation(nil)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: suisserPython() ?? "/usr/bin/false")
        process.environment = ProcessInfo.processInfo.environment.merging(["PYTHONDONTWRITEBYTECODE": "1"]) { _, new in new }
        process.arguments = [Bundle.main.resourcePath! + "/app_worker.py"] + files.map { $0.path }
        let output = Pipe(), errors = Pipe(), stdin = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = stdin
        input = stdin
        errors.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
        worker = process
        do { try process.run() } catch {
            worker = nil
            finishUI()
            warning(SG("Impossibile avviare l’invio: \(error.localizedDescription)", "Unable to start the transfer: \(error.localizedDescription)"))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()
            while true {
                let data = output.fileHandleForReading.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 10) {
                    let line = buffer.prefix(upTo: newline)
                    buffer.removeSubrange(...newline)
                    if let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        DispatchQueue.main.async { self.event(event) }
                    }
                }
            }
            process.waitUntilExit()
            DispatchQueue.main.async {
                self.worker = nil
                self.input = nil
                if self.cancellationRequested && !self.completed { self.finishCancelledUpload() }
                self.finishUI()
                if !self.completed {
                    self.state.stringValue = SG("Invio interrotto", "Transfer interrupted")
                    self.percent.stringValue = "—"
                    self.uploadBadge = "!"
                    self.updateBadge()
                }
            }
        }
    }
    func event(_ event: [String: Any]) {
        if cancellationRequested && ["status", "progress", "prompt"].contains(event["type"] as? String ?? "") { return }
        switch event["type"] as? String {
        case "status":
            state.stringValue = SGText(event["message"] as? String ?? SG("Invio in corso…", "Transfer in progress…"))
        case "progress":
            bar.stopAnimation(nil)
            bar.isIndeterminate = false
            let value = event["percent"] as? Double ?? 0
            bar.doubleValue = value
            percent.stringValue = String(format: "%.1f%%", value)
            let sent = event["sent"] as? Double ?? 0
            let total = event["total"] as? Double ?? 0
            let speed = event["speed"] as? Double ?? 0
            detail.stringValue = SG("\(ByteCountFormatter.string(fromByteCount: Int64(sent), countStyle: .file)) di \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)) · \(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file))/s", "\(ByteCountFormatter.string(fromByteCount: Int64(sent), countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)) · \(ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file))/s")
            NSApp.dockTile.badgeLabel = String(format: "%.0f%%", value)
            uploadBadge = String(format: "↑%.0f%%", value)
            updateBadge()
        case "uploaded":
            link = event["link"] as? String ?? ""
            copy.isEnabled = !link.isEmpty
            cancel.isEnabled = false
        case "complete":
            completed = true
            link = event["link"] as? String ?? ""
            bar.stopAnimation(nil)
            bar.isIndeterminate = false
            bar.doubleValue = 100
            percent.stringValue = "100%"
            state.stringValue = SG("Invio completato", "Transfer complete")
            detail.stringValue = SG("Link copiato e salvato nello storico · scadenza 15 giorni", "Link copied and saved to history · expires in 15 days")
            if let warnings = event["warnings"] as? [String], !warnings.isEmpty {
                detail.stringValue = SG("Invio riuscito con avvisi · conserva il link mostrato", "Transfer completed with warnings · keep the displayed link")
            }
            copy.isEnabled = !link.isEmpty
            NSApp.dockTile.badgeLabel = "✓"
            uploadBadge = ""
            updateBadge()
            statusItem.button?.toolTip = SG("Suisser — ultimo invio completato", "Suisser — last upload completed")
            archive?.load()
        case "error":
            if cancellationRequested { finishCancelledUpload(); return }
            completed = true
            bar.stopAnimation(nil)
            bar.isIndeterminate = false
            state.stringValue = SG("Invio non completato", "Transfer not completed")
            percent.stringValue = "—"
            NSApp.dockTile.badgeLabel = nil
            uploadBadge = "!"
            updateBadge()
            warning(event["message"] as? String ?? SG("Errore imprevisto.", "Unexpected error."))
        case "cancelled":
            finishCancelledUpload()
        case "prompt":
            let alert = NSAlert()
            alert.messageText = (event["code"] as? Bool == true) ? SG("Verifica email", "Email verification") : "Suisser"
            alert.informativeText = SGText(event["message"] as? String ?? "")
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: SG("Annulla", "Cancel"))
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
            if event["code"] as? Bool == true { alert.accessoryView = field }
            let accepted = alert.runModal() == .alertFirstButtonReturn
            if !accepted { cancellationRequested = true; uploadBadge = ""; updateBadge() }
            let answer: [String: Any] = ["answer": field.stringValue, "cancel": !accepted]
            if var data = try? JSONSerialization.data(withJSONObject: answer) {
                data.append(10)
                try? input?.fileHandleForWriting.write(contentsOf: data)
            }
        default: break
        }
    }
    func finishUI() {
        bar.stopAnimation(nil)
        bar.isIndeterminate = false
        send.isEnabled = !files.isEmpty
        chooseFiles.isEnabled = true
        chooseFolders.isEnabled = true
        cancel.isEnabled = false
        if !completed { uploadBadge = ""; updateBadge() }
    }
    func finishCancelledUpload() {
        completed = true
        cancellationRequested = true
        uploadBadge = ""
        updateBadge()
        NSApp.dockTile.badgeLabel = nil
        bar.stopAnimation(nil)
        bar.isIndeterminate = false
        bar.doubleValue = 0
        percent.stringValue = "—"
        state.stringValue = SG("Invio annullato da te", "Transfer cancelled by you")
        detail.stringValue = SG("Nessun invio in corso. Puoi scegliere altri file o riprovare.", "No transfer in progress. You can choose other files or try again.")
        statusItem.button?.toolTip = SG("Suisser — trascina qui file o cartelle; clic per aprire il menu", "Suisser — drop files or folders here; click to open the menu")
    }
    func warning(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Suisser"
        alert.informativeText = SGText(message)
        alert.runModal()
    }
    @objc func cancelUpload() {
        guard let process = worker, process.isRunning else { return }
        cancellationRequested = true
        uploadBadge = ""
        updateBadge()
        NSApp.dockTile.badgeLabel = nil
        process.terminate()
        cancel.isEnabled = false
        state.stringValue = SG("Annullamento in corso…", "Cancelling…")
    }
    @objc func copyLink() {
        guard !link.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
    }
    @objc func history() {
        if archive == nil { archive = History() }
        archive?.show()
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func showUpload() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func closeUpload() { window.close() }
    func mayClose() -> Bool {
        guard worker != nil || downloader?.worker != nil else { return true }
        let alert = NSAlert()
        alert.messageText = SG("Un trasferimento è ancora in corso", "A transfer is still in progress")
        alert.informativeText = SG("Puoi lasciarlo terminare o interromperlo.", "You can let it finish or stop it.")
        alert.addButton(withTitle: SG("Continua invio", "Continue transfer"))
        alert.addButton(withTitle: SG("Interrompi", "Stop"))
        if alert.runModal() == .alertSecondButtonReturn { cancelUpload(); downloader?.stop() }
        return false
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { true }
    @objc func windowOpened(_ notification: Notification) {
        guard let opened = notification.object as? NSWindow, opened.styleMask.contains(.titled) else { return }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        // Dock registration can replace the icon when returning from accessory mode.
        DispatchQueue.main.async {
            if let url = Bundle.main.url(forResource: "SuisserDock", withExtension: "png"),
               let icon = NSImage(contentsOf: url) {
                NSApp.applicationIconImage = icon
                NSApp.dockTile.display()
            }
        }
    }
    @objc func windowClosed(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow else { return }
        DispatchQueue.main.async {
            let hasOpenWindow = NSApp.windows.contains {
                $0 !== closed && $0.isVisible && $0.styleMask.contains(.titled)
            }
            if !hasOpenWindow { NSApp.setActivationPolicy(.accessory) }
        }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { mayClose() ? .terminateNow : .terminateCancel }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
