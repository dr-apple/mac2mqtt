import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var monitorTimer: Timer?
    private var settingsWindow: NSWindow?
    private var logsWindow: NSWindow?
    private var updateTimer: Timer?
    private var updateMenuItem: NSMenuItem?
    private var availableRelease: ReleaseInfo?
    private var updateBusy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        ensureBaseFiles()
        let migrated = migrateLegacyInstallIfNeeded()
        secureExistingConfig()
        syncRuntimeIfBundleChanged()
        buildMenu()
        refreshStateTitle()
        // Automatisch nach Updates suchen: kurz nach dem Start, danach alle 24 Stunden
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.checkForUpdates(interactive: false) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkForUpdates(interactive: false) }
        }
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStateTitle()
            }
        }
        if migrated {
            // Der Dienst liegt jetzt an einem neuen Ort: macOS fragt einmal neu nach dem lokalen Netzwerk.
            showAlert(tr("Mac2MQTT ist umgezogen", "Mac2MQTT has moved"),
                      tr("Einstellungen und Dienst liegen jetzt in ~/Library/Application Support/Mac2MQTT, das Passwort im Schlüsselbund.\n\nmacOS fragt gleich, ob „mac2mqttd“ Geräte im lokalen Netzwerk finden darf – bitte „Erlauben“ wählen, sonst erreicht der Dienst den MQTT-Broker nicht. (Nachträglich: Systemeinstellungen → Datenschutz & Sicherheit → Lokales Netzwerk.)",
                         "Settings and service now live in ~/Library/Application Support/Mac2MQTT, the password in the keychain.\n\nmacOS will ask whether “mac2mqttd” may find devices on your local network – please choose “Allow”, otherwise the service cannot reach the MQTT broker. (Later: System Settings → Privacy & Security → Local Network.)"))
        }
        // Noch nie eingerichtet: Einstellungen gleich öffnen
        if !FileManager.default.fileExists(atPath: Paths.plistPath) && readConfigFile(Paths.configPath) == nil {
            openSettings()
        }
    }

    /// Die laufende App noch einmal öffnen (Doppelklick in „Programme“) zeigt die Einstellungen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = makeMenuBarIcon()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.title = ""

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: tr("Status: unbekannt", "Status: unknown"), action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Dienst starten", "Start Service"), action: #selector(startServiceClicked), keyEquivalent: "s"))
        menu.addItem(NSMenuItem(title: tr("Dienst stoppen", "Stop Service"), action: #selector(stopServiceClicked), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: tr("Dienst neu starten", "Restart Service"), action: #selector(startServiceClicked), keyEquivalent: "r"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Einstellungen …", "Settings …"), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: tr("Logs", "Logs"), action: #selector(openLogs), keyEquivalent: "l"))
        menu.addItem(.separator())
        let update = NSMenuItem(title: tr("Nach Updates suchen …", "Check for Updates …"), action: #selector(updateMenuClicked), keyEquivalent: "u")
        menu.addItem(update)
        updateMenuItem = update
        let version = NSMenuItem(title: "Version \(Updater.currentVersion)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Beenden", "Quit"), action: #selector(quitApp), keyEquivalent: "q"))

        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
    }

    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()

        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            image.isTemplate = true
            return image
        }

        ctx.setStrokeColor(NSColor.labelColor.cgColor)
        ctx.setLineWidth(1.8)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setFillColor(NSColor.clear.cgColor)

        // Outer rounded shape: hybrid Finder/remote shell.
        let outer = NSBezierPath(roundedRect: NSRect(x: 1.2, y: 1.2, width: 15.6, height: 15.6), xRadius: 4.2, yRadius: 4.2)
        outer.stroke()

        // Vertical split like Finder face.
        let split = NSBezierPath()
        split.move(to: NSPoint(x: 9.0, y: 2.5))
        split.line(to: NSPoint(x: 9.0, y: 15.5))
        split.stroke()

        // Left side: finder-like eye + smile.
        let leftEye = NSBezierPath(ovalIn: NSRect(x: 5.2, y: 11.1, width: 1.5, height: 1.5))
        leftEye.fill()

        let smile = NSBezierPath()
        smile.move(to: NSPoint(x: 4.8, y: 6.5))
        smile.curve(to: NSPoint(x: 8.0, y: 5.7),
                    controlPoint1: NSPoint(x: 5.8, y: 5.2),
                    controlPoint2: NSPoint(x: 6.9, y: 5.3))
        smile.stroke()

        // Right side: remote control directional ring + buttons.
        let ring = NSBezierPath(ovalIn: NSRect(x: 10.2, y: 9.0, width: 4.0, height: 4.0))
        ring.stroke()

        let center = NSBezierPath(ovalIn: NSRect(x: 11.7, y: 10.5, width: 1.0, height: 1.0))
        center.fill()

        let button1 = NSBezierPath(ovalIn: NSRect(x: 11.0, y: 6.2, width: 1.2, height: 1.2))
        button1.fill()
        let button2 = NSBezierPath(ovalIn: NSRect(x: 13.0, y: 6.2, width: 1.2, height: 1.2))
        button2.fill()

        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private func setStatus(_ text: String) {
        statusItem.menu?.items.first?.title = "Status: \(text)"
    }

    private func refreshStateTitle() {
        setStatus(serviceIsRunning() ? tr("läuft", "running") : tr("gestoppt", "stopped"))
    }

    @objc private func startServiceClicked() {
        if let error = startServiceChecked() {
            showAlert(tr("Dienst konnte nicht gestartet werden", "The service could not be started"), error, style: .warning)
        }
        refreshStateTitle()
    }

    @objc private func stopServiceClicked() {
        stopService()
        refreshStateTitle()
    }

    @objc private func openSettings() {
        if let window = settingsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let cfg = loadConfig()
        let vc = SettingsViewController(config: cfg, onSave: { [weak self] newConfig in
            self?.saveSettings(newConfig)
        }, onCancel: { [weak self] in
            self?.settingsWindow?.close()
        })
        let window = NSWindow(contentViewController: vc)
        window.title = tr("Mac2MQTT Einstellungen", "Mac2MQTT Settings")
        window.setContentSize(NSSize(width: 540, height: 470))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    private func saveSettings(_ config: AppConfig) {
        if let error = saveConfig(config) {
            showAlert(tr("Fehler", "Error"), error, style: .warning)
            return
        }
        settingsWindow?.close()
        let running = serviceIsRunning()
        let alert = NSAlert()
        alert.messageText = tr("Einstellungen gespeichert", "Settings saved")
        alert.informativeText = running
            ? tr("Dienst jetzt neu starten, damit die Änderungen gelten?", "Restart the service now so the changes take effect?")
            : tr("Der Dienst läuft noch nicht. Jetzt starten? Er startet danach bei jeder Anmeldung automatisch.",
                 "The service is not running yet. Start it now? It will then start automatically at every login.")
        alert.addButton(withTitle: running ? tr("Neu starten", "Restart") : tr("Dienst starten", "Start Service"))
        alert.addButton(withTitle: tr("Später", "Later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            startServiceClicked()
        }
    }

    @objc private func openLogs() {
        let vc = LogsViewController()
        let window = NSWindow(contentViewController: vc)
        window.title = tr("Mac2MQTT Logs", "Mac2MQTT Logs")
        window.setContentSize(NSSize(width: 820, height: 500))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        logsWindow = window
    }

    @objc private func updateMenuClicked() {
        if let release = availableRelease {
            askToInstall(release)
        } else {
            checkForUpdates(interactive: true)
        }
    }

    /// interactive = vom Menü ausgelöst (dann auch „aktuell“/Fehler melden).
    private func checkForUpdates(interactive: Bool) {
        guard !updateBusy else { return }
        updateBusy = true
        Task { @MainActor in
            defer { updateBusy = false }
            do {
                let release = try await Updater.fetchLatest()
                guard Updater.isNewer(release.version, than: Updater.currentVersion) else {
                    availableRelease = nil
                    updateMenuItem?.title = tr("Nach Updates suchen …", "Check for Updates …")
                    if interactive {
                        showAlert(tr("Kein Update", "No update"),
                                  tr("Mac2MQTT \(Updater.currentVersion) ist aktuell.", "Mac2MQTT \(Updater.currentVersion) is up to date."))
                    }
                    return
                }
                availableRelease = release
                updateMenuItem?.title = tr("Update auf \(release.version) installieren …", "Install update \(release.version) …")
                // Automatisch nur einmal pro Version nachfragen
                let key = "updateAskedVersion"
                if interactive || UserDefaults.standard.string(forKey: key) != release.version {
                    UserDefaults.standard.set(release.version, forKey: key)
                    askToInstall(release)
                }
            } catch {
                if interactive {
                    showAlert(tr("Update-Prüfung fehlgeschlagen", "Update check failed"), error.localizedDescription, style: .warning)
                }
            }
        }
    }

    private func askToInstall(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = tr("Mac2MQTT \(release.version) ist verfügbar", "Mac2MQTT \(release.version) is available")
        let notes = release.notes.count > 900 ? String(release.notes.prefix(900)) + " …" : release.notes
        alert.informativeText = tr("Installiert: ", "Installed: ") + "\(Updater.currentVersion)\n\n\(notes)\n\n"
            + tr("Die App wird ersetzt und neu gestartet, der Dienst danach automatisch aktualisiert.",
                 "The app is replaced and relaunched; the service is updated automatically afterwards.")
        alert.addButton(withTitle: tr("Installieren", "Install"))
        alert.addButton(withTitle: tr("Später", "Later"))
        alert.addButton(withTitle: tr("Release ansehen", "View Release"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            updateMenuItem?.title = tr("Update wird installiert …", "Installing update …")
            Task { @MainActor in
                do { try await Updater.install(release) } catch {
                    updateMenuItem?.title = tr("Update auf \(release.version) installieren …", "Install update \(release.version) …")
                    showAlert(tr("Update fehlgeschlagen", "Update failed"), error.localizedDescription, style: .warning)
                }
            }
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func showAlert(_ title: String, _ message: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

final class SettingsViewController: NSViewController {
    private var config: AppConfig
    private let onSave: (AppConfig) -> Void
    private let onCancel: () -> Void

    private let computerName = NSTextField()
    private let mqttHost = NSTextField()
    private let mqttPort = NSTextField()
    private let mqttUser = NSTextField()
    private let mqttPass = NSSecureTextField()
    private let mqttTls = NSButton(checkboxWithTitle: tr("MQTT über TLS", "Use TLS for MQTT"), target: nil, action: nil)
    private let topicBase = NSTextField()
    private let volumeInterval = NSTextField()
    private let batteryInterval = NSTextField()
    private let displayInterval = NSTextField()
    private let mediaInterval = NSTextField()

    init(config: AppConfig, onSave: @escaping (AppConfig) -> Void, onCancel: @escaping () -> Void) {
        self.config = config
        self.onSave = onSave
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        view = root

        let grid = NSGridView(views: [
            [label(tr("Computername", "Computer name")), computerName],
            [label("MQTT Host"), mqttHost],
            [label("MQTT Port"), mqttPort],
            [label(tr("MQTT Benutzer", "MQTT user")), mqttUser],
            [label(tr("MQTT Passwort", "MQTT password")), mqttPass],
            [label(tr("Basis-Topic", "Topic base")), topicBase],
            [label(tr("Lautstärke-Intervall (s)", "Volume interval (s)")), volumeInterval],
            [label(tr("Akku-Intervall (s)", "Battery interval (s)")), batteryInterval],
            [label(tr("Monitor-Intervall (s)", "Display interval (s)")), displayInterval],
            [label(tr("Medien-Intervall (s)", "Media interval (s)")), mediaInterval]
        ])
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill

        let hint = NSTextField(wrappingLabelWithString: tr("Das Passwort wird im Schlüsselbund gespeichert, nicht in der Konfigurationsdatei.",
                                                           "The password is stored in the keychain, not in the configuration file."))
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.translatesAutoresizingMaskIntoConstraints = false

        let saveButton = NSButton(title: tr("Speichern", "Save"), target: self, action: #selector(saveTapped))
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        let cancelButton = NSButton(title: tr("Abbrechen", "Cancel"), target: self, action: #selector(cancelTapped))
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        mqttTls.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(grid)
        root.addSubview(mqttTls)
        root.addSubview(hint)
        root.addSubview(saveButton)
        root.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            mqttTls.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 16),
            mqttTls.leadingAnchor.constraint(equalTo: grid.leadingAnchor),

            hint.topAnchor.constraint(equalTo: mqttTls.bottomAnchor, constant: 10),
            hint.leadingAnchor.constraint(equalTo: grid.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: grid.trailingAnchor),

            saveButton.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 18),
            saveButton.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            saveButton.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -16),
            cancelButton.centerYAnchor.constraint(equalTo: saveButton.centerYAnchor),
            cancelButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -10)
        ])

        fillValues()
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 12)
        return l
    }

    private func fillValues() {
        computerName.stringValue = config.computerName
        mqttHost.stringValue = config.mqtt.host
        mqttPort.stringValue = String(config.mqtt.port)
        mqttUser.stringValue = config.mqtt.username ?? ""
        mqttPass.stringValue = config.mqtt.password ?? ""
        topicBase.stringValue = config.topics.base
        volumeInterval.stringValue = String(Int(config.intervals.volumeSeconds))
        batteryInterval.stringValue = String(Int(config.intervals.batterySeconds))
        displayInterval.stringValue = String(Int(config.intervals.displaySeconds ?? 5))
        mediaInterval.stringValue = String(Int(config.intervals.mediaSeconds ?? 1))
        mqttTls.state = config.mqtt.useTLS ? .on : .off
    }

    @objc private func cancelTapped() {
        onCancel()
    }

    @objc private func saveTapped() {
        config.computerName = computerName.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.mqtt.host = mqttHost.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.mqtt.port = Int(mqttPort.stringValue) ?? 1883
        config.mqtt.username = mqttUser.stringValue.isEmpty ? nil : mqttUser.stringValue
        config.mqtt.password = mqttPass.stringValue.isEmpty ? nil : mqttPass.stringValue
        config.mqtt.useTLS = mqttTls.state == .on
        config.topics.base = topicBase.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.intervals.volumeSeconds = TimeInterval(Int(volumeInterval.stringValue) ?? 2)
        config.intervals.batterySeconds = TimeInterval(Int(batteryInterval.stringValue) ?? 60)
        config.intervals.displaySeconds = TimeInterval(Int(displayInterval.stringValue) ?? 5)
        config.intervals.mediaSeconds = TimeInterval(Int(mediaInterval.stringValue) ?? 1)
        onSave(config)
    }
}

final class LogsViewController: NSViewController {
    private let textView = NSTextView()
    private var timer: Timer?

    override func loadView() {
        let root = NSView()
        view = root

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.autoresizingMask = [.width]
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        let out = lastLogLines(Paths.logsPath, 400)
        let err = lastLogLines(Paths.errorsPath, 100)
        textView.string = "=== \(Paths.logsPath) ===\n\(out.isEmpty ? "(empty)" : out)\n\n=== \(Paths.errorsPath) ===\n\(err.isEmpty ? "(empty)" : err)"
        textView.scrollToEndOfDocument(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
