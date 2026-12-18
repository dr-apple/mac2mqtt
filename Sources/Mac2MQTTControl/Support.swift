import AppKit
import Foundation
import Yams

// MARK: - Sprache

/// UI-Texte: Deutsch, wenn die bevorzugte Systemsprache Deutsch ist, sonst Englisch.
let isGerman: Bool = (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("de")
func tr(_ de: String, _ en: String) -> String { isGerman ? de : en }

// MARK: - Pfade

enum Paths {
    static let home = NSHomeDirectory()
    /// Standardort für App-Daten unter macOS
    static let supportDir = "\(home)/Library/Application Support/Mac2MQTT"
    static let daemonPath = "\(supportDir)/mac2mqttd"
    static let nowPlayingLibName = "libMac2MQTTNowPlaying.dylib"
    static let nowPlayingLibPath = "\(supportDir)/\(nowPlayingLibName)"
    static let configPath = "\(supportDir)/mac2mqtt.yaml"
    static let serviceLabel = "com.example.mac2mqttd"
    static let plistPath = "\(home)/Library/LaunchAgents/\(serviceLabel).plist"
    static let logsPath = "\(home)/Library/Logs/mac2mqttd.log"
    static let errorsPath = "\(home)/Library/Logs/mac2mqttd.error.log"
    /// Ort bis Version 0.13.x
    static let legacyDir = "\(home)/mac2mqtt"
}

// MARK: - Prozesse

@discardableResult
func run(_ command: String, _ args: [String], input: String? = nil) -> (Int32, String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    let inPipe = Pipe()
    if input != nil { process.standardInput = inPipe }
    do {
        try process.run()
    } catch {
        return (-1, "Failed to run \(command): \(error.localizedDescription)")
    }
    if let input {
        inPipe.fileHandleForWriting.write(Data(input.utf8))
        try? inPipe.fileHandleForWriting.close()
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

// MARK: - Schlüsselbund

/// MQTT-Passwort im Anmelde-Schlüsselbund statt im Klartext in der YAML.
///
/// Der Eintrag wird mit `security … -A` angelegt: Jedes Programm des angemeldeten Benutzers darf ihn
/// ohne Nachfrage lesen. Das ist Absicht: mac2mqttd ist nur ad-hoc signiert, nach jedem Update ändert sich
/// seine Signatur, und ein an die Binärdatei gebundener Eintrag würde dann eine Nachfrage auslösen, die
/// ein LaunchAgent nicht beantworten kann. Das Passwort steht so trotzdem nicht mehr im Klartext auf der Platte
/// und nicht in Backups der Konfigurationsdatei.
enum Keychain {
    static let service = "Mac2MQTT"
    static let account = "mqtt-password"

    static func read() -> String? {
        let (code, out) = run("/usr/bin/security", ["find-generic-password", "-s", service, "-a", account, "-w"])
        guard code == 0 else { return nil }
        let value = out.hasSuffix("\n") ? String(out.dropLast()) : out
        return value.isEmpty ? nil : value
    }

    /// Speichert das Passwort (nil/leer löscht den Eintrag). Das Passwort geht als Hex über stdin,
    /// taucht also nicht in der Prozessliste auf.
    @discardableResult
    static func write(_ password: String?) -> String? {
        _ = run("/usr/bin/security", ["delete-generic-password", "-s", service, "-a", account])
        guard let password, !password.isEmpty else { return nil }
        let hex = password.utf8.map { String(format: "%02x", $0) }.joined()
        let cmd = "add-generic-password -A -s \(service) -a \(account) -l \"Mac2MQTT MQTT\" -X \(hex)\n"
        let (code, out) = run("/usr/bin/security", ["-i"], input: cmd)
        if code != 0 || read() != password {
            return tr("Passwort konnte nicht im Schlüsselbund gespeichert werden: ", "Could not store the password in the keychain: ") + out
        }
        return nil
    }
}

// MARK: - Konfiguration

struct AppConfig: Codable {
    struct MQTT: Codable {
        var host: String
        var port: Int
        var username: String?
        var password: String?
        var useTLS: Bool
        var keepAliveSeconds: UInt16
    }

    struct Topics: Codable {
        var base: String
    }

    struct Intervals: Codable {
        var volumeSeconds: TimeInterval
        var batterySeconds: TimeInterval
        var displaySeconds: TimeInterval?
        var mediaSeconds: TimeInterval?
    }

    var computerName: String
    var mqtt: MQTT
    var topics: Topics
    var intervals: Intervals
}

func defaultConfig() -> AppConfig {
    AppConfig(
        computerName: Host.current().localizedName?.replacingOccurrences(of: " ", with: "-").lowercased() ?? "my-macbook",
        mqtt: .init(host: "127.0.0.1", port: 1883, username: nil, password: nil, useTLS: false, keepAliveSeconds: 30),
        topics: .init(base: "mac2mqtt"),
        intervals: .init(volumeSeconds: 2, batterySeconds: 60, displaySeconds: 5, mediaSeconds: 1)
    )
}

func readConfigFile(_ path: String) -> AppConfig? {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    return try? YAMLDecoder().decode(AppConfig.self, from: content)
}

/// Konfiguration für die Oberfläche: YAML + Passwort aus dem Schlüsselbund.
func loadConfig() -> AppConfig {
    var cfg = readConfigFile(Paths.configPath) ?? defaultConfig()
    if cfg.mqtt.password?.isEmpty ?? true { cfg.mqtt.password = Keychain.read() }
    return cfg
}

/// Speichert die YAML ohne Passwort (nur für den Benutzer lesbar) und das Passwort im Schlüsselbund.
func saveConfig(_ config: AppConfig) -> String? {
    ensureBaseFiles()
    if let error = Keychain.write(config.mqtt.password) { return error }
    var fileConfig = config
    fileConfig.mqtt.password = nil
    do {
        let yaml = try YAMLEncoder().encode(fileConfig)
        try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.configPath)
        return nil
    } catch {
        return tr("Konfiguration konnte nicht gespeichert werden: ", "Could not save the configuration: ") + error.localizedDescription
    }
}

func ensureBaseFiles() {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: Paths.supportDir, withIntermediateDirectories: true)
    try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Paths.supportDir)
    try? fm.createDirectory(atPath: "\(Paths.home)/Library/LaunchAgents", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: "\(Paths.home)/Library/Logs", withIntermediateDirectories: true)
}

/// Sicherheit für bestehende Installationen: Klartext-Passwort aus der YAML in den Schlüsselbund holen
/// und die Datei auf 0600 setzen.
func secureExistingConfig() {
    let fm = FileManager.default
    guard fm.fileExists(atPath: Paths.configPath) else { return }
    if let cfg = readConfigFile(Paths.configPath), let pw = cfg.mqtt.password, !pw.isEmpty {
        if Keychain.write(pw) == nil {
            var clean = cfg
            clean.mqtt.password = nil
            if let yaml = try? YAMLEncoder().encode(clean) {
                try? yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
            }
        }
    }
    try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.configPath)
}

// MARK: - Dienst (LaunchAgent)

func bundledResourcePath(_ name: String) -> String? {
    Bundle.main.resourceURL?.appendingPathComponent(name).path
}

func filesDiffer(_ firstPath: String, _ secondPath: String) -> Bool {
    guard let first = try? Data(contentsOf: URL(fileURLWithPath: firstPath)),
          let second = try? Data(contentsOf: URL(fileURLWithPath: secondPath)) else {
        return true
    }
    return first != second
}

/// Kopiert mac2mqttd und den Now-Playing-Helfer aus dem App-Bundle nach Application Support.
func installBundledRuntimeIfNeeded() -> String? {
    let fm = FileManager.default
    ensureBaseFiles()
    guard let bundledDaemon = bundledResourcePath("mac2mqttd"), fm.fileExists(atPath: bundledDaemon) else {
        return tr("Der Dienst fehlt im App-Bundle. Bitte die App neu laden.", "The service is missing from the app bundle. Please download the app again.")
    }
    do {
        for (source, target) in [(bundledDaemon, Paths.daemonPath),
                                 (bundledResourcePath(Paths.nowPlayingLibName) ?? "", Paths.nowPlayingLibPath)] {
            guard fm.fileExists(atPath: source) else { continue }
            if !fm.fileExists(atPath: target) || filesDiffer(source, target) {
                try? fm.removeItem(atPath: target)
                try fm.copyItem(atPath: source, toPath: target)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target)
            }
        }
        if !fm.fileExists(atPath: Paths.configPath) {
            let yaml = try YAMLEncoder().encode(defaultConfig())
            try yaml.write(toFile: Paths.configPath, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.configPath)
        }
    } catch {
        return tr("Installation des Dienstes fehlgeschlagen: ", "Installing the service failed: ") + error.localizedDescription
    }
    return nil
}

func writeLaunchAgentPlist() -> String? {
    // KeepAlive nur nach Absturz: beendet sich mac2mqttd sauber (z. B. weil schon eine Instanz läuft),
    // startet launchd ihn nicht endlos neu.
    let content = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Label</key>
        <string>\(Paths.serviceLabel)</string>
        <key>ProgramArguments</key>
        <array>
            <string>\(Paths.daemonPath)</string>
            <string>--config</string>
            <string>\(Paths.configPath)</string>
        </array>
        <key>WorkingDirectory</key>
        <string>\(Paths.supportDir)</string>
        <key>RunAtLoad</key>
        <true/>
        <key>KeepAlive</key>
        <dict>
            <key>SuccessfulExit</key>
            <false/>
        </dict>
        <key>StandardOutPath</key>
        <string>\(Paths.logsPath)</string>
        <key>StandardErrorPath</key>
        <string>\(Paths.errorsPath)</string>
    </dict>
    </plist>
    """
    do {
        try content.write(toFile: Paths.plistPath, atomically: true, encoding: .utf8)
        return nil
    } catch {
        return tr("LaunchAgent konnte nicht geschrieben werden: ", "Could not write the LaunchAgent: ") + error.localizedDescription
    }
}

var serviceTarget: String { "gui/\(getuid())/\(Paths.serviceLabel)" }

/// true nur, wenn launchd den Dienst wirklich als laufend meldet (nicht nur geladen).
func serviceIsRunning() -> Bool {
    let (code, out) = run("/bin/launchctl", ["print", serviceTarget])
    return code == 0 && out.contains("state = running")
}

func serviceIsLoaded() -> Bool {
    run("/bin/launchctl", ["print", serviceTarget]).0 == 0
}

func lastLogLines(_ path: String, _ count: Int) -> String {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return "" }
    return text.split(separator: "\n", omittingEmptySubsequences: true).suffix(count).joined(separator: "\n")
}

/// Startet (oder startet neu) und prüft, ob der Dienst läuft. Gibt bei Fehler eine Meldung mit Logauszug zurück.
func startServiceChecked() -> String? {
    if let installError = installBundledRuntimeIfNeeded() { return installError }
    if let err = writeLaunchAgentPlist() { return err }
    let domain = "gui/\(getuid())"
    _ = run("/bin/launchctl", ["bootout", serviceTarget])
    let (bootCode, bootOut) = run("/bin/launchctl", ["bootstrap", domain, Paths.plistPath])
    _ = run("/bin/launchctl", ["enable", serviceTarget])
    _ = run("/bin/launchctl", ["kickstart", "-k", serviceTarget])
    for _ in 0..<12 {
        Thread.sleep(forTimeInterval: 0.25)
        if serviceIsRunning() { break }
    }
    Thread.sleep(forTimeInterval: 1.0)   // kurz laufen lassen: Konfigurationsfehler beenden ihn sofort
    if serviceIsRunning() { return nil }
    var msg = tr("Der Dienst läuft nicht.", "The service is not running.")
    if bootCode != 0 && !bootOut.isEmpty { msg += "\n\nlaunchctl: \(bootOut.trimmingCharacters(in: .whitespacesAndNewlines))" }
    let err = lastLogLines(Paths.errorsPath, 6)
    let log = lastLogLines(Paths.logsPath, 6)
    if !err.isEmpty { msg += "\n\n\(err)" } else if !log.isEmpty { msg += "\n\n\(log)" }
    return msg
}

func stopService() {
    _ = run("/bin/launchctl", ["bootout", serviceTarget])
}

// MARK: - Umzug von ~/mac2mqtt (bis 0.13.x)

/// Zieht eine alte Installation aus ~/mac2mqtt nach ~/Library/Application Support/Mac2MQTT um:
/// Konfiguration übernehmen (Passwort in den Schlüsselbund), Dienst aus dem Bundle installieren,
/// LaunchAgent auf die neuen Pfade umstellen und neu starten, alte Programmdateien entfernen.
/// Andere Dateien in ~/mac2mqtt (z. B. eigene Sicherungen) bleiben liegen.
/// Gibt true zurück, wenn umgezogen wurde.
@MainActor
@discardableResult
func migrateLegacyInstallIfNeeded() -> Bool {
    let fm = FileManager.default
    let legacyConfig = "\(Paths.legacyDir)/mac2mqtt.yaml"
    guard fm.fileExists(atPath: legacyConfig), !fm.fileExists(atPath: Paths.configPath) else { return false }
    ensureBaseFiles()
    do {
        try fm.copyItem(atPath: legacyConfig, toPath: Paths.configPath)
    } catch {
        return false
    }
    secureExistingConfig()
    if serviceIsLoaded() {
        _ = startServiceChecked()          // schreibt die neue plist und startet den Dienst vom neuen Ort
    } else {
        _ = installBundledRuntimeIfNeeded()
        if fm.fileExists(atPath: Paths.plistPath) { _ = writeLaunchAgentPlist() }
    }
    for name in ["mac2mqttd", Paths.nowPlayingLibName, "mac2mqtt.yaml"] {
        try? fm.removeItem(atPath: "\(Paths.legacyDir)/\(name)")
    }
    if let rest = try? fm.contentsOfDirectory(atPath: Paths.legacyDir), rest.filter({ $0 != ".DS_Store" }).isEmpty {
        try? fm.removeItem(atPath: Paths.legacyDir)
    }
    return true
}
