import AppKit

final class DownloadJob: Codable {
    var id = UUID().uuidString
    var link: String
    var title: String
    var state = "In attesa"
    var message = "In coda"
    var percent = 0.0
    var received: Int64 = 0
    var total: Int64 = 0
    var speed: Int64 = 0
    var folder: String?
    var created = Date()
    init(_ link: String) { self.link = link; title = SG("Trasferimento ", "Transfer ") + String(URL(string: link)?.lastPathComponent.prefix(8) ?? "") }
    var canCancel: Bool { state == "In attesa" || state == "In corso" || state == "Annullamento" }
}

final class Download: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 540), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let urlField = NSTextField()
    let table = NSTableView()
    let state = NSTextField(labelWithString: SG("Nessun download selezionato", "No download selected"))
    let detail = NSTextField(labelWithString: "")
    let summary = NSTextField(labelWithString: SG("Nessun trasferimento in corso", "No transfer in progress"))
    let percent = NSTextField(labelWithString: "—")
    let bar = NSProgressIndicator()
    var add: NSButton!
    var cancel: NSButton!
    var reveal: NSButton!
    var retry: NSButton!
    var remove: NSButton!
    var clear: NSButton!
    let undoHistory = UndoManager()
    var worker: Process?
    var input: Pipe?
    var currentID: String?
    var jobs: [DownloadJob] = []
    var onProgress: ((String) -> Void)?
    var onActivityChange: ((Int) -> Void)?
    var lastLink = ""
    var lastOpened = Date.distantPast
    var lastSaved = Date.distantPast
    let archive = suisserDataURL.appendingPathComponent("Download.json")
    var activeCount: Int { jobs.filter { $0.canCancel }.count }

    override init() {
        super.init()
        try? FileManager.default.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: archive), let saved = try? JSONDecoder().decode([DownloadJob].self, from: data) {
            jobs = saved
            for job in jobs where job.canCancel { job.state = "Interrotto"; job.message = "Interrotto alla chiusura dell’app. Puoi riprovare." }
        }
        window.title = SG("Download", "Downloads")
        window.minSize = NSSize(width: 780, height: 500)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        let root = window.contentView!
        // Use the same top spacing as Invia; the list absorbs window resizing.
        let title = label(SG("Download", "Downloads"), 28, 480, 420, 34, size: 26, weight: .semibold)
        title.autoresizingMask = [.minYMargin]
        root.addSubview(title)
        summary.frame = NSRect(x: 28, y: 452, width: 764, height: 22)
        summary.textColor = .secondaryLabelColor
        summary.autoresizingMask = [.width, .minYMargin]
        root.addSubview(summary)
        clear = button(SG("Svuota storico…", "Clear history…"), #selector(clearHistory), 622, 480, 170)
        clear.autoresizingMask = [.minXMargin, .minYMargin]
        clear.toolTip = SG("Rimuovi le voci concluse, senza eliminare i file scaricati", "Remove completed entries without deleting downloaded files")
        urlField.frame = NSRect(x: 28, y: 461, width: 620, height: 30)
        urlField.placeholderString = SG("Incolla un link di trasferimento", "Paste a transfer link")
        urlField.font = .systemFont(ofSize: 14)
        urlField.autoresizingMask = [.width, .minYMargin]
        urlField.setAccessibilityLabel(SG("Link del trasferimento da scaricare", "Transfer link to download"))
        root.addSubview(urlField)
        add = button(SG("Scarica", "Download"), #selector(start), 666, 459, 126)
        add.autoresizingMask = [.minXMargin, .minYMargin]
        add.keyEquivalent = "\r"
        add.image = NSImage(systemSymbolName: "arrow.down", accessibilityDescription: nil)
        add.imagePosition = .imageLeading
        let linkRow = NSStackView(views: [urlField, add])
        linkRow.orientation = .horizontal
        linkRow.alignment = .centerY
        linkRow.spacing = 12
        linkRow.translatesAutoresizingMaskIntoConstraints = false
        urlField.translatesAutoresizingMaskIntoConstraints = false
        add.translatesAutoresizingMaskIntoConstraints = false
        urlField.controlSize = .large
        root.addSubview(linkRow)
        NSLayoutConstraint.activate([
            linkRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 28),
            linkRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28),
            linkRow.topAnchor.constraint(equalTo: root.topAnchor, constant: 108),
            linkRow.heightAnchor.constraint(equalToConstant: 32),
            urlField.heightAnchor.constraint(equalToConstant: 32),
            add.heightAnchor.constraint(equalToConstant: 32),
            add.widthAnchor.constraint(equalToConstant: 126)
        ])
        let scroll = NSScrollView(frame: NSRect(x: 28, y: 222, width: 764, height: 155))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        table.rowHeight = 58
        table.intercellSpacing = NSSize(width: 16, height: 2)
        table.style = .inset
        table.headerView = nil
        table.usesAlternatingRowBackgroundColors = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        for (name, width) in [("file", CGFloat(470)), ("state", CGFloat(245))] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(name))
            column.width = width
            column.minWidth = name == "file" ? 300 : 180
            table.addTableColumn(column)
        }
        scroll.documentView = table
        root.addSubview(scroll)
        let divider = NSBox(frame: NSRect(x: 28, y: 208, width: 764, height: 1))
        divider.boxType = .separator
        divider.autoresizingMask = [.width]
        root.addSubview(divider)
        state.frame = NSRect(x: 28, y: 168, width: 650, height: 24)
        state.font = .systemFont(ofSize: 14, weight: .medium)
        state.lineBreakMode = .byTruncatingMiddle
        state.autoresizingMask = [.width]
        root.addSubview(state)
        percent.frame = NSRect(x: 690, y: 165, width: 102, height: 28)
        percent.font = .monospacedDigitSystemFont(ofSize: 22, weight: .semibold)
        percent.alignment = .right
        percent.autoresizingMask = [.minXMargin]
        root.addSubview(percent)
        bar.frame = NSRect(x: 28, y: 139, width: 764, height: 14)
        bar.style = .bar
        bar.isIndeterminate = false
        bar.maxValue = 100
        bar.autoresizingMask = [.width]
        bar.setAccessibilityLabel(SG("Avanzamento del download selezionato", "Selected download progress"))
        root.addSubview(bar)
        detail.frame = NSRect(x: 28, y: 108, width: 764, height: 22)
        detail.textColor = .secondaryLabelColor
        detail.autoresizingMask = [.width]
        root.addSubview(detail)
        reveal = button(SG("Mostra nel Finder", "Show in Finder"), #selector(openFolder), 28, 40, 170)
        reveal.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        reveal.imagePosition = .imageLeading
        retry = button(SG("Riprova", "Retry"), #selector(retrySelected), 214, 40, 118)
        remove = button(SG("Rimuovi voce", "Remove entry"), #selector(removeSelectedHistory), 348, 40, 142)
        remove.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        remove.imagePosition = .imageLeading
        remove.toolTip = SG("Rimuovi dallo storico; il file scaricato resta sul Mac", "Remove from history; the downloaded file stays on your Mac")
        cancel = button(SG("Annulla download", "Cancel download"), #selector(cancelSelected), 614, 40, 178)
        cancel.autoresizingMask = [.minXMargin]
        refresh()
        if !jobs.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
    }

    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = NSRect(x: x, y: y, width: width, height: height)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.lineBreakMode = .byTruncatingMiddle
        return field
    }
    func button(_ title: String, _ selector: Selector, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> NSButton {
        let button = NSButton(title: title, target: self, action: selector)
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.font = .systemFont(ofSize: 13)
        button.frame = NSRect(x: x, y: y, width: width, height: 32)
        window.contentView!.addSubview(button)
        return button
    }
    func show() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); refresh() }
    static func valid(_ value: String) -> Bool {
        guard let url = URL(string: value), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, ["swisstransfer.com", "www.swisstransfer.com"].contains(url.host ?? "") else { return false }
        return url.path.range(of: "^/dl?/[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}/?$", options: .regularExpression) != nil
    }
    func canonical(_ value: String) -> String? {
        guard Download.valid(value), let url = URL(string: value) else { return nil }
        let route = url.path.hasPrefix("/d/") ? "d" : "dl"
        return "https://www.swisstransfer.com/" + route + "/" + url.lastPathComponent.lowercased()
    }
    func accept(_ value: String) {
        guard let link = canonical(value) else { showError(SG("Il link di trasferimento non è valido.", "This transfer link is invalid.")); return }
        show()
        if let existing = jobs.first(where: { $0.link == link && $0.canCancel }) {
            select(existing)
            return
        }
        if link == lastLink && Date().timeIntervalSince(lastOpened) < 15 { return }
        lastLink = link
        lastOpened = Date()
        enqueue(link)
    }
    @objc func start() {
        guard let link = canonical(urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else { showError(SG("Inserisci un link di trasferimento valido.", "Enter a valid transfer link.")); return }
        enqueue(link)
        urlField.stringValue = ""
    }
    func enqueue(_ link: String) {
        let job = DownloadJob(link)
        jobs.insert(job, at: 0)
        refresh()
        select(job)
        save(force: true)
        runNext()
    }
    func select(_ job: DownloadJob) {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) { table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        updateDetail()
    }
    var selected: DownloadJob? { table.selectedRow >= 0 && table.selectedRow < jobs.count ? jobs[table.selectedRow] : nil }
    func refresh() {
        let chosen = selected?.id
        table.reloadData()
        if let chosen = chosen, let index = jobs.firstIndex(where: { $0.id == chosen }) { table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        let queued = jobs.filter { $0.state == "In attesa" }.count
        summary.stringValue = worker == nil ? (jobs.count == 1 ? SG("1 trasferimento", "1 transfer") : SG("\(jobs.count) trasferimenti", "\(jobs.count) transfers")) + SG(" · i file restano sul Mac", " · files stay on your Mac") : SG("1 download in corso", "1 download in progress") + (queued > 0 ? SG(" · \(queued) in coda", " · \(queued) queued") : "") + SG(" · continua anche a finestra chiusa", " · continues when the window is closed")
        onActivityChange?(activeCount)
        clear.isEnabled = jobs.contains { !$0.canCancel }
        updateDetail()
    }
    func updateDetail() {
        guard let job = selected else {
            state.stringValue = SG("Incolla un link per iniziare", "Paste a link to get started")
            detail.stringValue = SG("Destinazione: ", "Destination: ") + suisserDisplayPath(suisserDownloadDirectory)
            percent.stringValue = "—"
            bar.isIndeterminate = false; bar.doubleValue = 0
            reveal.isEnabled = false; cancel.isEnabled = false; retry.isEnabled = false; remove.isEnabled = false
            return
        }
        state.stringValue = SGText(job.message)
        percent.stringValue = job.state == "Completato" ? "100%" : job.state == "In corso" && job.total > 0 ? String(format: "%.1f%%", job.percent) : "—"
        bar.isIndeterminate = job.state == "In corso" && job.total == 0
        if bar.isIndeterminate { bar.startAnimation(nil) } else { bar.stopAnimation(nil); bar.doubleValue = job.percent }
        if job.state == "Completato" { detail.stringValue = SG("Salvato in: ", "Saved in: ") + (job.folder.map { suisserDisplayPath(URL(fileURLWithPath: $0)) } ?? suisserDisplayPath(suisserDownloadDirectory)) }
        else if job.total > 0 {
            detail.stringValue = SG("\(ByteCountFormatter.string(fromByteCount: job.received, countStyle: .file)) di \(ByteCountFormatter.string(fromByteCount: job.total, countStyle: .file))", "\(ByteCountFormatter.string(fromByteCount: job.received, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: job.total, countStyle: .file))") + (job.state == "In corso" ? " · \(ByteCountFormatter.string(fromByteCount: job.speed, countStyle: .file))/s" : "")
        } else { detail.stringValue = job.state == "In attesa" ? SG("Partirà al termine del download attuale", "It will start when the current download finishes") : job.link }
        reveal.isEnabled = job.folder != nil
        cancel.isEnabled = job.canCancel && job.state != "Annullamento"
        retry.isEnabled = ["Errore", "Annullato", "Interrotto"].contains(job.state)
        remove.isEnabled = !job.canCancel
    }
    func numberOfRows(in tableView: NSTableView) -> Int { jobs.count }
    func tableViewSelectionDidChange(_ notification: Notification) { updateDetail() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let job = jobs[row]
        if tableColumn?.identifier.rawValue == "state" {
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 56))
            let field = NSTextField(labelWithString: job.state == "In corso" && job.total > 0 ? String(format: SG("In corso · %.1f%%", "In progress · %.1f%%"), job.percent) : SGText(job.state))
            field.font = .monospacedDigitSystemFont(ofSize: 13, weight: job.state == "In corso" ? .medium : .regular)
            field.frame = NSRect(x: 0, y: 18, width: 204, height: 22)
            field.alignment = .right
            field.autoresizingMask = [.width]
            view.addSubview(field)
            return view
        }
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 450, height: 56))
        let image = NSImageView(frame: NSRect(x: 4, y: 15, width: 26, height: 26))
        image.image = NSImage(systemSymbolName: job.state == "Completato" ? "checkmark.circle" : "arrow.down.circle", accessibilityDescription: nil)
        image.imageScaling = .scaleProportionallyUpOrDown
        image.contentTintColor = .secondaryLabelColor
        view.addSubview(image)
        let title = label(job.title, 44, 28, 390, 20, size: 14, weight: .medium)
        title.autoresizingMask = [.width]; title.toolTip = job.title
        view.addSubview(title)
        let date = DateFormatter()
        date.locale = Locale(identifier: sgItalian ? "it_IT" : "en_GB")
        date.dateFormat = "dd/MM/yyyy · HH:mm"
        let metadata = (job.total > 0 ? ByteCountFormatter.string(fromByteCount: job.total, countStyle: .file) + " · " : "") + date.string(from: job.created)
        let subtitle = label(metadata, 44, 8, 390, 18)
        subtitle.toolTip = job.link
        subtitle.textColor = .secondaryLabelColor
        subtitle.autoresizingMask = [.width]
        view.addSubview(subtitle)
        return view
    }
    func save(force: Bool = false) {
        if !force && Date().timeIntervalSince(lastSaved) < 1 { return }
        lastSaved = Date()
        if let data = try? JSONEncoder().encode(Array(jobs.prefix(200))) { try? data.write(to: archive, options: .atomic) }
    }
    func runNext() {
        guard worker == nil, let job = jobs.reversed().first(where: { $0.state == "In attesa" }) else { return }
        job.state = "In corso"; job.message = "Lettura del trasferimento…"
        currentID = job.id
        let process = Process(), output = Pipe(), errors = Pipe(), stdin = Pipe()
        process.executableURL = URL(fileURLWithPath: suisserPython() ?? "/usr/bin/false")
        process.environment = ProcessInfo.processInfo.environment.merging(["PYTHONDONTWRITEBYTECODE": "1"]) { _, new in new }
        process.arguments = [Bundle.main.resourcePath! + "/download_worker.py", job.link, suisserDownloadDirectory.path]
        process.standardOutput = output; process.standardError = errors; process.standardInput = stdin
        errors.fileHandleForReading.readabilityHandler = { handle in _ = handle.availableData }
        worker = process; input = stdin
        onProgress?("↓…")
        do { try process.run() } catch {
            worker = nil; currentID = nil; job.state = "Errore"; job.message = error.localizedDescription
            refresh(); save(force: true); runNext(); return
        }
        refresh(); save(force: true)
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()
            while true {
                let data = output.fileHandleForReading.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 10) {
                    let line = buffer.prefix(upTo: newline); buffer.removeSubrange(...newline)
                    if let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        DispatchQueue.main.async { self.event(event, job: job) }
                    }
                }
            }
            process.waitUntilExit()
            DispatchQueue.main.async {
                if job.state == "In corso" || job.state == "Annullamento" {
                    job.state = job.state == "Annullamento" ? "Annullato" : "Errore"
                    job.message = job.state == "Annullato" ? SG("Download annullato", "Download cancelled") : SG("Download interrotto", "Download interrupted")
                }
                self.worker = nil; self.input = nil; self.currentID = nil
                self.onProgress?(""); self.refresh(); self.save(force: true); self.runNext()
            }
        }
    }
    func event(_ event: [String: Any], job: DownloadJob) {
        switch event["type"] as? String {
        case "status": job.message = event["message"] as? String ?? SG("Download in corso…", "Download in progress…")
        case "destination":
            job.folder = event["folder"] as? String
            job.total = Int64(event["total"] as? Double ?? 0)
            if let title = event["title"] as? String { job.title = title }
        case "progress":
            job.percent = event["percent"] as? Double ?? 0
            job.received = Int64(event["sent"] as? Double ?? 0)
            job.total = Int64(event["total"] as? Double ?? 0)
            job.speed = Int64(event["speed"] as? Double ?? 0)
            onProgress?(String(format: "↓%.0f%%", job.percent))
        case "complete": job.state = "Completato"; job.message = "Download completato"; job.percent = 100
        case "error":
            job.state = job.state == "Annullamento" ? "Annullato" : "Errore"
            job.message = job.state == "Annullato" ? SG("Download annullato. I file già completati restano sul Mac.", "Download cancelled. Files already completed remain on your Mac.") : event["message"] as? String ?? SG("Errore nel download", "Download error")
        case "prompt":
            let alert = NSAlert(); alert.messageText = SG("Password del trasferimento", "Transfer password")
            alert.informativeText = SGText(event["message"] as? String ?? "")
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24)); alert.accessoryView = field
            alert.addButton(withTitle: SG("Scarica", "Download")); alert.addButton(withTitle: SG("Annulla", "Cancel"))
            let accepted = alert.runModal() == .alertFirstButtonReturn
            if var data = try? JSONSerialization.data(withJSONObject: ["answer": field.stringValue, "cancel": !accepted]) {
                data.append(10); try? input?.fileHandleForWriting.write(contentsOf: data)
            }
        default: break
        }
        refresh(); save(force: job.state != "In corso")
    }
    @objc func cancelSelected() {
        guard let job = selected, job.canCancel else { return }
        if job.id == currentID { job.state = "Annullamento"; job.message = "Annullamento in corso…"; worker?.terminate() }
        else { job.state = "Annullato"; job.message = "Rimosso dalla coda prima del download" }
        refresh(); save(force: true)
    }
    @objc func retrySelected() { if let job = selected { enqueue(job.link) } }
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undoHistory }
    @objc func removeSelectedHistory() {
        guard let job = selected, !job.canCancel else { return }
        removeFromHistory([job])
    }
    @objc func clearHistory() {
        let removable = jobs.filter { !$0.canCancel }
        guard !removable.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = SG("Svuotare lo storico download?", "Clear download history?")
        let explanation = removable.count == 1 ? SG("Verrà rimossa una voce conclusa o interrotta.", "One completed or interrupted entry will be removed.") : SG("Verranno rimosse \(removable.count) voci concluse o interrotte.", "\(removable.count) completed or interrupted entries will be removed.")
        alert.informativeText = explanation + SG(" I file scaricati e i download attivi restano. Puoi ripristinare le voci con ⌘Z.", " Downloaded files and active downloads will remain. You can restore the entries with ⌘Z.")
        alert.addButton(withTitle: SG("Svuota storico", "Clear history"))
        alert.addButton(withTitle: SG("Annulla", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { removeFromHistory(removable) }
    }
    func removeFromHistory(_ removed: [DownloadJob]) {
        let ids = Set(removed.map { $0.id })
        let original = jobs
        do {
            let backups = archive.deletingLastPathComponent().appendingPathComponent("Download rimossi")
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
            let snapshot = try JSONEncoder().encode(removed)
            try snapshot.write(to: backups.appendingPathComponent(UUID().uuidString + ".json"), options: .atomic)
            jobs.removeAll { ids.contains($0.id) && !$0.canCancel }
            try JSONEncoder().encode(jobs).write(to: archive, options: .atomic)
        } catch { jobs = original; showError(SG("Impossibile aggiornare lo storico: \(error.localizedDescription)", "Unable to update history: \(error.localizedDescription)")); return }
        undoHistory.registerUndo(withTarget: self) { owner in owner.restoreHistory(removed) }
        undoHistory.setActionName(removed.count == 1 ? SG("Rimozione dallo storico download", "Remove from download history") : SG("Svuotamento storico download", "Clear download history"))
        table.deselectAll(nil)
        window.makeFirstResponder(table)
        refresh()
    }
    func restoreHistory(_ restored: [DownloadJob]) {
        for job in restored where !jobs.contains(where: { $0.id == job.id }) { jobs.append(job) }
        jobs.sort { $0.created > $1.created }
        save(force: true)
        refresh()
        if let first = restored.first { select(first) }
    }
    @objc func stop() {
        for job in jobs where job.state == "In attesa" { job.state = "Annullato"; job.message = "Download annullato" }
        if let current = jobs.first(where: { $0.id == currentID }) { current.state = "Annullamento" }
        worker?.terminate(); refresh(); save(force: true)
    }
    @objc func openFolder() { if let path = selected?.folder { NSWorkspace.shared.open(URL(fileURLWithPath: path)) } }
    func showError(_ message: String) { let alert = NSAlert(); alert.messageText = SG("Download", "Downloads"); alert.informativeText = SGText(message); alert.runModal() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { true }
}
