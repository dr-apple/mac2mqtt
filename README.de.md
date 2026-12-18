# mac2mqtt (`mac2mqttd` + `mac2mqtt-ui`)

[English](README.md) · **Deutsch**

<img src="docs/images/icon-1024.png" alt="Mac2MQTT App-Symbol" width="96" align="right">

![mac2mqtt](docs/images/banner.svg)

Modernisierte Swift-Version von [`mac2mqtt`](https://github.com/bessarabov/mac2mqtt) für aktuelle macOS-Versionen. Der Mac meldet seinen Zustand per MQTT und nimmt Befehle an – ideal für Home Assistant.

- `mac2mqttd` = Dienst (MQTT + macOS-Steuerung)
- `mac2mqtt-ui` = Menüleisten-App (Start/Stopp/Neustart, Einstellungen, Logs, Updates)
- Eine App für **Apple Silicon und Intel** (Universal), ab macOS 14

![So funktioniert's: Menüleisten-App → mac2mqttd → MQTT → Home Assistant](docs/images/how-it-works.svg)

## Video

[![Video: „Dein Mac. In Home Assistant.“ – Mac2MQTT auf YouTube](docs/images/video-thumbnail.jpg)](https://youtu.be/dFKfCVW2rZc)

▶ **[Auf YouTube ansehen](https://youtu.be/dFKfCVW2rZc)** (ca. 3 Minuten): Installation über den Home-Assistant-Marketplace und alle Funktionen in Aktion. Dazu gibt es einen [40-Sekunden-Short](https://youtube.com/shorts/s4F8T1BCyOY).

## Schnellstart

1. Neueste Version unter [Releases](https://github.com/dr-apple/mac2mqtt/releases) laden (`Mac2MQTT.zip`, läuft auf Apple Silicon und Intel) und `Mac2MQTT.app` nach „Programme“ ziehen.
2. App starten – beim ersten Start öffnen sich die **Einstellungen**: MQTT-Host, Benutzer, Passwort und Computername eintragen, **Speichern**.
3. Die App bietet an, den Dienst zu starten – **Dienst starten**, fertig. Klappt der Start nicht, zeigt sie die Fehlermeldung aus dem Log. In MQTT erscheinen die Topics unter `mac2mqtt/<computerName>/…`.
4. In Home Assistant die Integration [Mac2MQTT für Home Assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant) installieren – dann gibt es pro Mac ein Gerät mit allen Entitäten.

Die Oberfläche ist Deutsch oder Englisch, je nach Systemsprache.

![Beispiel: Status-Topics mitlesen und Befehle senden](docs/images/mqtt-topics.svg)

## Updates

Ab Version 0.13 sucht die Menüleisten-App selbst nach neuen Versionen: kurz nach dem Start und danach alle 24 Stunden (oder sofort über **Nach Updates suchen …**). Gibt es ein neues Release, fragt sie einmal nach; **Installieren** lädt `Mac2MQTT.zip` von GitHub, ersetzt die App, startet sie neu und bringt den Dienst (`mac2mqttd` und den Now-Playing-Helfer) automatisch auf den neuen Stand. Die installierte Version steht im Menü.

Von 0.12 oder älter einmal von Hand aktualisieren (App ersetzen, starten) – danach geht es automatisch. Beim ersten Start von 0.14 zieht eine bestehende Installation aus `~/mac2mqtt` automatisch um (siehe [Konfiguration](#konfiguration)).

**Betas:** Testversionen erscheinen als *Pre-Release* (z. B. `0.15-beta1`) und werden von der Update-Funktion nicht automatisch angeboten – wer testen möchte, lädt sie von Hand. Eine Beta gilt als älter als die fertige Version (`0.15-beta2` < `0.15`), Tester bekommen die fertige Version also wieder automatisch.

## Konfiguration

Alle Dateien des Dienstes liegen im macOS-Standardordner für App-Daten:

| Datei | Zweck |
|---|---|
| `~/Library/Application Support/Mac2MQTT/mac2mqtt.yaml` | Konfiguration (nur für den eigenen Benutzer lesbar, `0600`) |
| `~/Library/Application Support/Mac2MQTT/mac2mqttd` | Dienst |
| `~/Library/Application Support/Mac2MQTT/libMac2MQTTNowPlaying.dylib` | Now-Playing-Helfer |
| `~/Library/LaunchAgents/com.example.mac2mqttd.plist` | LaunchAgent (startet den Dienst bei der Anmeldung) |
| `~/Library/Logs/mac2mqttd.log` | Log |

```yaml
computerName: "my-macbook"

mqtt:
  host: "192.168.1.10"
  port: 1883
  username: "mac2mqtt"
  useTLS: false
  keepAliveSeconds: 30

topics:
  base: "mac2mqtt"

intervals:
  volumeSeconds: 2
  batterySeconds: 60
  displaySeconds: 5
  mediaSeconds: 1
```

Das **MQTT-Passwort** steht nicht in der Datei, sondern im Anmelde-Schlüsselbund (Eintrag „Mac2MQTT MQTT“, Dienst `Mac2MQTT`, Account `mqtt-password`). Die Menüleisten-App schreibt Datei und Schlüsselbund für dich. Der Eintrag ist für Programme des angemeldeten Benutzers ohne Nachfrage lesbar, weil der Hintergrunddienst keinen Schlüsselbund-Dialog beantworten kann. Ein `password:` in der YAML funktioniert weiterhin (z. B. ohne App), die App verschiebt es beim nächsten Start in den Schlüsselbund.

**Umzug von älteren Versionen:** Liegt noch eine Installation in `~/mac2mqtt`, übernimmt die App beim Start die Konfiguration, verschiebt das Passwort in den Schlüsselbund, installiert den Dienst am neuen Ort, stellt den LaunchAgent um und startet ihn neu. Danach werden `mac2mqttd`, der Helfer und die alte YAML in `~/mac2mqtt` gelöscht; andere Dateien dort bleiben liegen.

**Nur eine Instanz:** `mac2mqttd` hält eine Sperre (`mac2mqttd.lock`). Läuft schon ein Dienst – etwa nach einem Update per Kopieren über eine bestehende Installation oder bei einem zusätzlichen Start im Terminal –, beendet sich der zweite sofort mit einem Hinweis im Log.

## Funktionen

- Publiziert:
  - `status/alive`
  - `status/volume`
  - `status/mute`
  - `status/battery` (nur bei Macs mit internem Akku)
  - `status/power_source` (`ac_power` oder `battery`, nur bei Macs mit internem Akku)
  - `status/display` (`true` = Monitor an, `false` = Monitor aus)
  - `status/display_changed_at` (ISO-8601-Zeitstempel des letzten Monitor-Statuswechsels)
  - `status/locked` (`true` = Benutzer-Session ist gesperrt)
  - `status/media_playing` (`true` = Wiedergabe läuft, `false` = pausiert/gestoppt)
- Reagiert auf:
  - `command/volume`
  - `command/mute`
  - `command/sleep`
  - `command/shutdown`
  - `command/displaysleep`
  - `command/displaywake`
  - `command/display` (`sleep` oder `wake`)
  - `command/say` (Payload wird per macOS-Sprachausgabe vorgelesen; laufende Wiedergabe und Mute werden vorher pausiert/geändert und danach wiederhergestellt)
  - `command/notification` (Payload als Text oder JSON: `{"title":"Titel","message":"Text"}`; erscheint immer als Vordergrund-Dialog)
  - `command/screensaver` (Name eines nachinstallierten `.saver`)
  - `command/app` (App per Payload als Name/Pfad/Bundle-ID starten oder aktivieren)
  - `command/media_playback` (`play`, `pause` oder `toggle`)
  - `command/play_pause` (Alias für `toggle`)

Damit kannst du z.B. unter `<base>/<computerName>/status/display` sehen, ob mindestens ein angeschlossener Monitor aktiv ist, und unter `<base>/<computerName>/status/display_changed_at`, wann dieser Zustand zuletzt gewechselt hat.
Auf Macs ohne internen Akku werden `status/battery` und `status/power_source` nicht veröffentlicht; vorhandene retained Werte werden einmal gelöscht.
Apps können per Payload als Name (`Safari`), Bundle-ID (`com.apple.Safari`), Pfad (`/Applications/Safari.app`) oder JSON (`{"name":"Safari"}`) gestartet bzw. aktiviert werden.
Der Media-Status hat ein eigenes Polling-Intervall (`intervals.mediaSeconds`, Standard: `1`), damit Play/Pause schneller erkannt wird als Display- oder Battery-Status.

Topic-Schema:

`<base>/<computerName>/status/...` und `<base>/<computerName>/command/...`

## Selbst bauen

Voraussetzung: Xcode (für den Universal-Build über `swift build --arch arm64 --arch x86_64`).

```bash
git clone https://github.com/dr-apple/mac2mqtt
cd mac2mqtt
./build-app.sh
```

Danach liegen `dist/Mac2MQTT.app` (Universal) und `dist/Mac2MQTT.zip` bereit. Die Versionsnummer kommt aus der Datei `VERSION`.

**Signatur:** Releases sind mit einem gleichbleibenden, selbst signierten Zertifikat („Mac2MQTT Code Signing“, kein Apple-Entwicklerkonto, nicht notariell beglaubigt) signiert. Dadurch behält macOS die Freigabe „Lokales Netzwerk“ für `mac2mqttd` über Updates hinweg, und die Update-Funktion installiert nur Updates mit demselben Zertifikat. Eigene Builds ohne dieses Zertifikat werden ad-hoc signiert; dann fragt macOS nach jedem neuen Build einmal nach dem lokalen Netzwerk.

Releases baut eine **GitHub Action** (`.github/workflows/build.yml`): Sie baut bei jedem Push und Pull Request zur Kontrolle und hängt bei einem veröffentlichten Release `Mac2MQTT.zip` an (der Tag muss zu `VERSION` passen). Die fertige App liegt deshalb nicht mehr im Repo.

## Build (Entwicklung)

```bash
swift build -c release
```

Binaries liegen danach unter `./.build/release/` (`mac2mqttd`, `mac2mqtt-ui`, `libMac2MQTTNowPlaying.dylib`).

## Setup ohne App

1. Ordner anlegen:

```bash
mkdir -p ~/Library/Application\ Support/Mac2MQTT
```

2. Dienst, Helfer und Config kopieren:

```bash
cp ./.build/release/mac2mqttd ./.build/release/libMac2MQTTNowPlaying.dylib ~/Library/Application\ Support/Mac2MQTT/
cp ./mac2mqtt.yaml.example ~/Library/Application\ Support/Mac2MQTT/mac2mqtt.yaml
chmod 600 ~/Library/Application\ Support/Mac2MQTT/mac2mqtt.yaml
```

3. `mac2mqtt.yaml` anpassen. Das Passwort entweder als `password:` eintragen oder in den Schlüsselbund legen:

```bash
security add-generic-password -A -s Mac2MQTT -a mqtt-password -l "Mac2MQTT MQTT" -w
```

## Als Daemon starten (launchd)

Hinweis: Fuer User-Hintergrunddienste ist `LaunchAgents` der moderne und sichere Weg.

```bash
cp ./com.example.mac2mqttd.plist ~/Library/LaunchAgents/com.example.mac2mqttd.plist
```

Dann in der plist `USERNAME` ersetzen und laden:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.example.mac2mqttd.plist
launchctl enable gui/$(id -u)/com.example.mac2mqttd
launchctl kickstart -k gui/$(id -u)/com.example.mac2mqttd
```

Stoppen:

```bash
launchctl bootout gui/$(id -u)/com.example.mac2mqttd
```

## Testlauf ohne launchd

```bash
~/Library/Application\ Support/Mac2MQTT/mac2mqttd --config ~/Library/Application\ Support/Mac2MQTT/mac2mqtt.yaml
```

Läuft der Dienst schon über launchd, beendet sich der zweite Start mit „Another mac2mqttd instance is already running“.

## Menüleisten-App

Die App verwaltet `launchd` für dich und schreibt Config und plist an die richtigen Stellen. Im Menü:

- **Einstellungen …** – MQTT, Topics, Intervalle (mit **Abbrechen** / **Speichern**)
- **Dienst starten / stoppen / neu starten** – Startfehler werden mit Logauszug angezeigt
- **Logs** – die letzten Zeilen von `mac2mqttd.log` und `mac2mqttd.error.log`
- **Nach Updates suchen …** und die installierte Version

## Log

`mac2mqttd` schreibt im syslog-Stil mit Zeitstempel und Stufe, durchgehend Englisch:

```text
2026-12-18T14:03:12.345+01:00 mac2mqttd[1234] <Notice>: Starting mac2mqttd 0.14 (arm64)
2026-12-18T14:03:12.512+01:00 mac2mqttd[1234] <Notice>: Now Playing helper started (…/libMac2MQTTNowPlaying.dylib)
2026-12-18T14:03:12.690+01:00 mac2mqttd[1234] <Notice>: Connected to MQTT broker 192.168.1.10:1883
```

Stufen: `Debug`, `Info`, `Notice`, `Warning`, `Error`.

## Home Assistant

Die MQTT-Topics sind bewusst kompatibel zur bisherigen `mac2mqtt`-Logik gehalten, damit bestehende Automationen weiter funktionieren. Am bequemsten geht es mit der HACS-Integration [mac2mqtt-for-home-assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant).

Ohne Integration, z. B. ein einfacher MQTT-Sensor:

```yaml
mqtt:
  binary_sensor:
    - name: MacBook gesperrt
      state_topic: mac2mqtt/my-macbook/status/locked
      payload_on: "true"
      payload_off: "false"
```

Und ein Befehl aus einer Automation:

```yaml
action: mqtt.publish
data:
  topic: mac2mqtt/my-macbook/command/notification
  payload: '{"title":"Haustür","message":"Es hat geklingelt"}'
```

## Fehlersuche

| Problem | Lösung |
|---|---|
| Keine Topics im Broker | In der Menüleiste **Logs** öffnen – meist falscher Host oder falsche Zugangsdaten (`Error`-Zeilen). |
| Lautstärke/Medien reagieren nicht | macOS fragt beim ersten Mal nach Automations-/Bedienungshilfen-Rechten – zulassen. |
| `media_playing` stimmt nicht / Play setzt falsche App fort | Seit macOS 15.4 sperrt Apple „Now Playing“ für fremde Programme. mac2mqttd fragt es deshalb über `/usr/bin/perl` mit `libMac2MQTTNowPlaying.dylib` ab. Im Log muss „Now Playing helper started“ stehen. |
| Dienst startet nicht | **Dienst starten** in der App zeigt den Fehler. Sonst `launchctl print gui/$(id -u)/com.example.mac2mqttd` und `~/Library/Logs/mac2mqttd.error.log`. |
| Log zeigt „No route to host“, obwohl der Broker erreichbar ist | macOS blockiert den Zugriff aufs lokale Netzwerk: Systemeinstellungen → Datenschutz & Sicherheit → **Lokales Netzwerk** → `mac2mqttd` einschalten. macOS fragt danach einmal, wenn der Dienst an einem neuen Ort liegt (z. B. nach dem Umzug auf 0.14). |
| „Another mac2mqttd instance is already running“ | Es läuft schon ein Dienst; nichts zu tun. Bei Zweifel: `pgrep -fl mac2mqttd`. |
| App lässt sich nach dem Download nicht öffnen | Die App ist nicht notariell beglaubigt: einmal per Rechtsklick → **Öffnen** starten (oder in Systemeinstellungen → Datenschutz & Sicherheit erlauben). |

## Mitmachen

Pull Requests sind willkommen. Die GitHub Action baut jeden PR als Universal-App; das Ergebnis steht als Artefakt zum Testen bereit.

## Lizenz

Siehe [LICENSE](LICENSE).
