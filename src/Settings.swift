import AppKit

let suisserDataURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SUISSER_DATA_DIR"] ??
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SwissTransfer/Dati").path,
    isDirectory: true)
let suisserSettingsURL = suisserDataURL.appendingPathComponent("Settings.json")
var suisserDownloadDirectory: URL {
    if let path = UserDefaults.standard.string(forKey: "DownloadDirectory"), !path.isEmpty {
        return URL(fileURLWithPath: path, isDirectory: true)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Suisser", isDirectory: true)
}
func suisserDisplayPath(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
func suisserPython() -> String? {
    ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"].first {
        FileManager.default.isExecutableFile(atPath: $0)
    }
}
extension App {
    @objc func showPreferences() {
        if preferences == nil {
            preferences = Preferences()
            preferences?.onUpdatesChanged = { [weak self] in self?.configureAutomaticUpdates() }
        }
        preferences?.show()
    }
    @objc func showAbout() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let credits = NSAttributedString(
            string: SG("Un progetto personale e indipendente per macOS.\nNon affiliato a Infomaniak.", "A personal, independent macOS project.\nNot affiliated with Infomaniak."),
            attributes: [.paragraphStyle: paragraph, .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Suisser", .applicationVersion: version, .version: build,
            .credits: credits
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
    var senderEmail: String {
        guard let data = try? Data(contentsOf: suisserSettingsURL),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return "" }
        return settings["sender_email"] ?? ""
    }
    func updateSenderLabel() {
        let email = senderEmail.isEmpty ? SG("Configura email mittente", "Set sender email") : senderEmail
        senderLabel.stringValue = email + SG(" · 15 giorni · 250 download", " · 15 days · 250 downloads")
    }
    @objc func editSenderEmail() { _ = configureSenderEmail() }
    @discardableResult func configureSenderEmail() -> Bool {
        let alert = NSAlert()
        alert.messageText = SG("Email del mittente", "Sender email")
        alert.informativeText = SG("Usa un tuo indirizzo email. Il servizio potrebbe inviarti un codice di verifica al primo invio. Non serve un account Infomaniak.", "Use your own email address. The service may email you a verification code on your first upload. An Infomaniak account is not required.")
        let field = NSTextField(string: senderEmail)
        field.placeholderString = "you@example.com"
        field.frame = NSRect(x: 0, y: 0, width: 340, height: 26)
        alert.accessoryView = field
        alert.addButton(withTitle: SG("Salva", "Save")); alert.addButton(withTitle: SG("Annulla", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        let email = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.count <= 254, email.range(of: "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$", options: .regularExpression) != nil else {
            warning(SG("Inserisci un indirizzo email valido.", "Enter a valid email address.")); return false
        }
        do {
            try FileManager.default.createDirectory(at: suisserDataURL, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: ["sender_email": email], options: .prettyPrinted)
            try data.write(to: suisserSettingsURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: suisserSettingsURL.path)
            updateSenderLabel()
            return true
        } catch { warning(error.localizedDescription); return false }
    }
}

final class Preferences: NSObject {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 330),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let automatic = NSButton(checkboxWithTitle: SG("Verifica automaticamente gli aggiornamenti", "Automatically check for updates"), target: nil, action: nil)
    let folder = NSTextField(labelWithString: "")
    var onUpdatesChanged: (() -> Void)?
    override init() {
        super.init()
        window.title = SG("Impostazioni", "Settings")
        window.isReleasedWhenClosed = false
        window.center()
        let root = window.contentView!
        func label(_ text: String, _ y: CGFloat, bold: Bool = false) -> NSTextField {
            let view = NSTextField(wrappingLabelWithString: text)
            view.font = .systemFont(ofSize: 13, weight: bold ? .semibold : .regular)
            view.frame = NSRect(x: 28, y: y, width: 524, height: 38)
            root.addSubview(view); return view
        }
        _ = label(SG("Aggiornamenti", "Updates"), 264, bold: true)
        automatic.frame = NSRect(x: 28, y: 239, width: 524, height: 24)
        automatic.target = self; automatic.action = #selector(toggleAutomatic)
        root.addSubview(automatic)
        let hint = label(SG("Controlla all’avvio e ogni 24 ore mentre l’app è aperta. Gli aggiornamenti non vengono installati automaticamente.", "Check at startup and every 24 hours while the app is running. Updates are never installed automatically."), 190)
        hint.textColor = .secondaryLabelColor
        let divider = NSBox(frame: NSRect(x: 28, y: 171, width: 524, height: 1))
        divider.boxType = .separator; root.addSubview(divider)
        _ = label(SG("Cartella dei download", "Download folder"), 117, bold: true)
        folder.frame = NSRect(x: 28, y: 91, width: 524, height: 24)
        folder.lineBreakMode = .byTruncatingMiddle
        folder.isSelectable = true; root.addSubview(folder)
        let choose = NSButton(title: SG("Scegli cartella…", "Choose folder…"), target: self, action: #selector(chooseFolder))
        choose.bezelStyle = .rounded; choose.frame = NSRect(x: 24, y: 44, width: 180, height: 32)
        root.addSubview(choose)
        let reset = NSButton(title: SG("Ripristina predefinita", "Restore default"), target: self, action: #selector(resetFolder))
        reset.bezelStyle = .rounded; reset.frame = NSRect(x: 220, y: 44, width: 200, height: 32)
        root.addSubview(reset)
        refresh()
    }
    func refresh() {
        automatic.state = UserDefaults.standard.bool(forKey: "AutomaticallyCheckUpdates") ? .on : .off
        folder.stringValue = suisserDisplayPath(suisserDownloadDirectory)
        folder.toolTip = suisserDownloadDirectory.path
    }
    func show() { refresh(); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func toggleAutomatic() {
        UserDefaults.standard.set(automatic.state == .on, forKey: "AutomaticallyCheckUpdates")
        onUpdatesChanged?()
    }
    @objc func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.canCreateDirectories = true; panel.allowsMultipleSelection = false
        panel.directoryURL = suisserDownloadDirectory
        panel.prompt = SG("Scegli", "Choose")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            UserDefaults.standard.set(url.path, forKey: "DownloadDirectory")
            self.refresh()
        }
    }
    @objc func resetFolder() { UserDefaults.standard.removeObject(forKey: "DownloadDirectory"); refresh() }
}
