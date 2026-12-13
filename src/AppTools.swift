import AppKit

extension App {
    func addTools(to menu: NSMenu) {
        for (title, action) in [
            (SG("Informazioni su Suisser", "About Suisser"), #selector(showAbout)),
            (SG("Impostazioni…", "Settings…"), #selector(showPreferences)),
            (SG("Email mittente…", "Sender email…"), #selector(editSenderEmail)),
            (SG("Installa estensione Chrome…", "Install Chrome extension…"), #selector(installChromeExtension)),
            (SG("Verifica aggiornamenti…", "Check for updates…"), #selector(checkForUpdates))
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            if action == #selector(showPreferences) { item.keyEquivalent = "," }
            item.target = self
            menu.addItem(item)
        }
    }

    @objc func installChromeExtension() {
        guard let python = suisserPython() else {
            warning(SG("Installa Python 3 prima di configurare l’estensione.", "Install Python 3 before setting up the extension.")); return
        }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            warning(SG("Installa Google Chrome prima di configurare l’estensione.", "Install Google Chrome before setting up the extension."))
            return
        }
        let fm = FileManager.default
        let support = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SwissTransfer")
        let folder = support.appendingPathComponent("Chrome SwissTransfer")
        let hosts = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
        do {
            guard let resources = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.createDirectory(at: hosts, withIntermediateDirectories: true)
            for name in ["manifest.json", "background.js", "content.js", "icon128.png"] {
                let source = resources.appendingPathComponent("Chrome Extension").appendingPathComponent(name)
                try Data(contentsOf: source).write(to: folder.appendingPathComponent(name), options: .atomic)
            }
            let bridge = support.appendingPathComponent("browser_bridge.py")
            let original = try String(contentsOf: resources.appendingPathComponent("browser_bridge.py"), encoding: .utf8)
            let script = "#!" + python + "\n" + original.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
            try Data(script.utf8).write(to: bridge, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bridge.path)
            let host: [String: Any] = [
                "name": "it.giulioschiavo.swisstransfer", "description": "Suisser local download bridge",
                "path": bridge.path, "type": "stdio",
                "allowed_origins": ["chrome-extension://lejohnmpmbdlfepffdiajehnkcljafki/"]
            ]
            let data = try JSONSerialization.data(withJSONObject: host, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: hosts.appendingPathComponent("it.giulioschiavo.swisstransfer.json"), options: .atomic)
        } catch {
            warning(SG("Impossibile preparare l’estensione: ", "Unable to prepare the extension: ") + error.localizedDescription)
            return
        }
        let alert = NSAlert()
        alert.messageText = SG("Estensione Chrome pronta", "Chrome extension ready")
        alert.informativeText = SG(
            "In Chrome:\n1. Attiva Modalità sviluppatore.\n2. Premi Carica estensione non pacchettizzata.\n3. Seleziona la cartella indicata qui sotto.\n\nSe Suisser è già presente, premi Ricarica sulla sua scheda. L’estensione è facoltativa e avvia i download dai link del servizio.",
            "In Chrome:\n1. Enable Developer mode.\n2. Click Load unpacked.\n3. Select the folder shown below.\n\nIf Suisser is already listed, click Reload on its card. The optional extension starts downloads from supported transfer links.")
        let field = NSTextField(string: folder.path)
        field.isEditable = false; field.isSelectable = true
        field.frame = NSRect(x: 0, y: 0, width: 420, height: 44)
        field.lineBreakMode = .byTruncatingMiddle
        alert.accessoryView = field
        alert.addButton(withTitle: SG("Apri Chrome e cartella", "Open Chrome and folder"))
        alert.addButton(withTitle: SG("Fine", "Done"))
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder.path)
            NSWorkspace.shared.open([URL(string: "chrome://extensions/")!], withApplicationAt: chrome,
                                    configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error = error { DispatchQueue.main.async { self.warning(error.localizedDescription) } }
            }
        }
    }

    @objc func checkForUpdates() {
        performUpdateCheck(manual: true)
    }
    func configureAutomaticUpdates() {
        automaticUpdateTimer?.invalidate()
        automaticUpdateTimer = nil
        guard UserDefaults.standard.bool(forKey: "AutomaticallyCheckUpdates") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard UserDefaults.standard.bool(forKey: "AutomaticallyCheckUpdates") else { return }
            self?.performUpdateCheck(manual: false)
        }
        automaticUpdateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            self?.performUpdateCheck(manual: false)
        }
    }
    func refreshUpdateCommands() {
        func refresh(_ menu: NSMenu) {
            for item in menu.items {
                if item.action == #selector(checkForUpdates) {
                    item.title = availableUpdateVersion.map { SG("Suisser \($0) disponibile…", "Suisser \($0) available…") } ?? SG("Verifica aggiornamenti…", "Check for updates…")
                }
                if let submenu = item.submenu { refresh(submenu) }
            }
        }
        if let menu = NSApp.mainMenu { refresh(menu) }
        if let menu = statusItem.menu { refresh(menu) }
    }
    func performUpdateCheck(manual: Bool) {
        guard !checkingUpdates else { return }
        checkingUpdates = true
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let repository = "giulioschiavo/suisser"
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Suisser/\(current)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, error in
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self.checkingUpdates = false
                guard error == nil, let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let data = data, data.count < 2_000_000,
                      let release = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let tag = release["tag_name"] as? String else {
                    if manual { self.warning(SG("Impossibile verificare gli aggiornamenti. Controlla la connessione e riprova più tardi.", "Unable to check for updates. Check your connection and try again later.")) }
                    return
                }
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                guard version.range(of: "^[0-9]+(\\.[0-9]+){1,3}$", options: .regularExpression) != nil else {
                    if manual { self.warning(SG("La release usa un formato di versione non riconosciuto.", "The release uses an unrecognized version format.")) }; return
                }
                guard version.compare(current, options: .numeric) == .orderedDescending else {
                    self.availableUpdateVersion = nil
                    self.refreshUpdateCommands()
                    if manual { self.warning(SG("Suisser è aggiornata (\(current)).", "Suisser is up to date (\(current)).")) }; return
                }
                self.availableUpdateVersion = version
                self.refreshUpdateCommands()
                guard manual else { return }
                let available = NSAlert()
                available.messageText = SG("Disponibile Suisser \(version)", "Suisser \(version) is available")
                available.informativeText = SG("Apri la pagina ufficiale delle release per leggere le novità e scaricare l’aggiornamento.", "Open the repository’s release page to read what’s new and download the update.")
                available.addButton(withTitle: SG("Apri release", "Open release"))
                available.addButton(withTitle: SG("Più tardi", "Later"))
                if available.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(URL(string: "https://github.com/\(repository)/releases/latest")!)
                }
            }
        }.resume()
    }
}
