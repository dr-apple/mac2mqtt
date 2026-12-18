# mac2mqtt (`mac2mqttd` + `mac2mqtt-ui`)

**English** · [Deutsch](README.de.md)

<img src="docs/images/icon-1024.png" alt="Mac2MQTT app icon" width="96" align="right">

![mac2mqtt](docs/images/banner.svg)

A modernised Swift version of [`mac2mqtt`](https://github.com/bessarabov/mac2mqtt) for current macOS versions. Your Mac reports its state via MQTT and accepts commands – a perfect fit for Home Assistant.

- `mac2mqttd` = daemon (MQTT + macOS control)
- `mac2mqtt-ui` = menu bar app (start/stop/restart, settings, logs, updates)
- One app for **Apple Silicon and Intel** (Universal), macOS 14 or later

![How it works: menu bar app → mac2mqttd → MQTT → Home Assistant](docs/images/how-it-works.svg)

## Video

[![Video: “Dein Mac. In Home Assistant.” – Mac2MQTT on YouTube](docs/images/video-thumbnail.jpg)](https://youtu.be/dFKfCVW2rZc)

▶ **[Watch on YouTube](https://youtu.be/dFKfCVW2rZc)** (German, about 3 minutes): installation via the Home Assistant Marketplace and every feature in action. There is also a [40-second Short](https://youtube.com/shorts/s4F8T1BCyOY).

## Quick start

1. Download the latest version from [Releases](https://github.com/dr-apple/mac2mqtt/releases) (`Mac2MQTT.zip`, runs on Apple Silicon and Intel) and drag `Mac2MQTT.app` to *Applications*.
2. Launch it – on first launch the **Settings** open: enter MQTT host, user, password and computer name, **Save**.
3. The app offers to start the service – **Start Service**, done. If the start fails it shows the error from the log. The topics appear in MQTT under `mac2mqtt/<computerName>/…`.
4. In Home Assistant install the [Mac2MQTT for Home Assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant) integration – you get one device per Mac with all entities.

The user interface is German or English, following the system language.

![Example: watching the status topics and sending commands](docs/images/mqtt-topics.svg)

## Features

Publishes:

- `status/alive`
- `status/volume`
- `status/mute`
- `status/battery` (only on Macs with an internal battery)
- `status/power_source` (`ac_power` or `battery`, only on Macs with an internal battery)
- `status/display` (`true` = monitor on, `false` = monitor off)
- `status/display_changed_at` (ISO-8601 timestamp of the last monitor state change)
- `status/locked` (`true` = user session is locked)
- `status/media_playing` (`true` = playing, `false` = paused/stopped)

Reacts to:

- `command/volume`
- `command/mute`
- `command/sleep`
- `command/shutdown`
- `command/displaysleep`
- `command/displaywake`
- `command/display` (`sleep` or `wake`)
- `command/say` (payload is spoken with macOS text-to-speech; playback and mute are paused/changed before and restored afterwards)
- `command/notification` (payload as text or JSON: `{"title":"Title","message":"Text"}`; always shown as a foreground dialog)
- `command/screensaver` (name of an installed `.saver`)
- `command/app` (launch or activate an app by name/path/bundle ID)
- `command/media_playback` (`play`, `pause` or `toggle`)
- `command/play_pause` (alias for `toggle`)

For example, `<base>/<computerName>/status/display` tells you whether at least one connected monitor is active, and `<base>/<computerName>/status/display_changed_at` when that last changed.
On Macs without an internal battery, `status/battery` and `status/power_source` are not published; existing retained values are cleared once.
Apps can be launched/activated by name (`Safari`), bundle ID (`com.apple.Safari`), path (`/Applications/Safari.app`) or JSON (`{"name":"Safari"}`).
Media state has its own polling interval (`intervals.mediaSeconds`, default `1`) so play/pause is detected faster than display or battery state.

Topic scheme: `<base>/<computerName>/status/...` and `<base>/<computerName>/command/...`

## Updates

From version 0.13 the menu bar app checks for new versions itself: shortly after launch and then every 24 hours (or right away via **Check for Updates …**). When a new release is available it asks once; **Install** downloads `Mac2MQTT.zip` from GitHub, replaces the app, relaunches it and brings the service (`mac2mqttd` and the Now Playing helper) up to date automatically. The installed version is shown in the menu.

Coming from 0.12 or older, update once by hand (replace the app, launch it) – after that it is automatic. On the first launch of 0.14 an existing installation in `~/mac2mqtt` is migrated automatically (see [Configuration](#configuration)).

**Betas:** test versions are published as *pre-releases* (e.g. `0.15-beta1`) and are not offered by the updater – testers download them by hand. A beta counts as older than the final version (`0.15-beta2` < `0.15`), so testers get the final version automatically again.

## Configuration

All service files live in the standard macOS folder for app data:

| File | Purpose |
|---|---|
| `~/Library/Application Support/Mac2MQTT/mac2mqtt.yaml` | configuration (readable by your user only, `0600`) |
| `~/Library/Application Support/Mac2MQTT/mac2mqttd` | service |
| `~/Library/Application Support/Mac2MQTT/libMac2MQTTNowPlaying.dylib` | Now Playing helper |
| `~/Library/LaunchAgents/com.example.mac2mqttd.plist` | LaunchAgent (starts the service at login) |
| `~/Library/Logs/mac2mqttd.log` | log |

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

The **MQTT password** is not stored in the file but in the login keychain (item “Mac2MQTT MQTT”, service `Mac2MQTT`, account `mqtt-password`). The menu bar app writes both for you. The item can be read by your user's processes without a prompt, because the background service cannot answer a keychain dialog. A `password:` in the YAML still works (e.g. without the app); the app moves it to the keychain on its next launch.

**Migration from older versions:** if an installation still lives in `~/mac2mqtt`, the app takes over its configuration on launch, moves the password to the keychain, installs the service in the new place, switches the LaunchAgent and restarts it. `mac2mqttd`, the helper and the old YAML in `~/mac2mqtt` are then deleted; other files there are kept.

**Single instance:** `mac2mqttd` holds a lock (`mac2mqttd.lock`). If a service is already running – e.g. after updating by copying over an existing installation, or an extra start in Terminal – the second one exits right away with a note in the log.

## Build it yourself

Requires Xcode (for the universal build via `swift build --arch arm64 --arch x86_64`).

```bash
git clone https://github.com/dr-apple/mac2mqtt
cd mac2mqtt
./build-app.sh
```

You then get `dist/Mac2MQTT.app` (Universal) and `dist/Mac2MQTT.zip`. The version number comes from the `VERSION` file.

**Signing:** releases are signed with a stable, self-signed certificate (“Mac2MQTT Code Signing”, no Apple developer account, not notarized). macOS therefore keeps the “Local Network” permission for `mac2mqttd` across updates, and the updater only installs updates signed with the same certificate. Your own builds without that certificate are ad-hoc signed; macOS then asks once for local network access after every new build.

Releases are built by a **GitHub Action** (`.github/workflows/build.yml`): it builds every push and pull request as a check and attaches `Mac2MQTT.zip` to a published release (the tag must match `VERSION`). The built app is therefore no longer part of the repository.

## Build (development)

```bash
swift build -c release
```

Binaries are then in `./.build/release/` (`mac2mqttd`, `mac2mqtt-ui`, `libMac2MQTTNowPlaying.dylib`).

## Manual setup without the app

1. Create the folder: `mkdir -p ~/Library/Application\ Support/Mac2MQTT`
2. Copy service, helper and config:

   ```bash
   cp ./.build/release/mac2mqttd ./.build/release/libMac2MQTTNowPlaying.dylib ~/Library/Application\ Support/Mac2MQTT/
   cp ./mac2mqtt.yaml.example ~/Library/Application\ Support/Mac2MQTT/mac2mqtt.yaml
   chmod 600 ~/Library/Application\ Support/Mac2MQTT/mac2mqtt.yaml
   ```

3. Edit `mac2mqtt.yaml`. Put the password into the file as `password:` or into the keychain:

   ```bash
   security add-generic-password -A -s Mac2MQTT -a mqtt-password -l "Mac2MQTT MQTT" -w
   ```

4. Install the LaunchAgent: copy `com.example.mac2mqttd.plist` to `~/Library/LaunchAgents/`, replace `USERNAME`, then:

   ```bash
   launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.example.mac2mqttd.plist
   launchctl kickstart -k gui/$(id -u)/com.example.mac2mqttd
   ```

   Stop it with `launchctl bootout gui/$(id -u)/com.example.mac2mqttd`.

## Log

`mac2mqttd` logs in syslog style with timestamp and level, in English:

```text
2026-12-18T14:03:12.345+01:00 mac2mqttd[1234] <Notice>: Starting mac2mqttd 0.14 (arm64)
2026-12-18T14:03:12.512+01:00 mac2mqttd[1234] <Notice>: Now Playing helper started (…/libMac2MQTTNowPlaying.dylib)
2026-12-18T14:03:12.690+01:00 mac2mqttd[1234] <Notice>: Connected to MQTT broker 192.168.1.10:1883
```

Levels: `Debug`, `Info`, `Notice`, `Warning`, `Error`.

## Home Assistant

The MQTT topics are deliberately compatible with the original `mac2mqtt`, so existing automations keep working. The most convenient way is the HACS integration [mac2mqtt-for-home-assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant).

Without the integration, e.g. a plain MQTT sensor:

```yaml
mqtt:
  binary_sensor:
    - name: MacBook locked
      state_topic: mac2mqtt/my-macbook/status/locked
      payload_on: "true"
      payload_off: "false"
```

And a command from an automation:

```yaml
action: mqtt.publish
data:
  topic: mac2mqtt/my-macbook/command/notification
  payload: '{"title":"Front door","message":"Someone rang the bell"}'
```

## Troubleshooting

| Problem | Fix |
|---|---|
| No topics in the broker | Open **Logs** in the menu bar – usually a wrong host or credentials (`Error` lines). |
| Volume/media don't react | macOS asks for Automation/Accessibility permissions the first time – allow them. |
| `media_playing` is wrong / play resumes the wrong app | Since macOS 15.4 Apple blocks “Now Playing” for third-party processes. mac2mqttd therefore queries it through `/usr/bin/perl` with `libMac2MQTTNowPlaying.dylib`. The log must show “Now Playing helper started”. |
| Service doesn't start | **Start Service** in the app shows the error. Otherwise check `launchctl print gui/$(id -u)/com.example.mac2mqttd` and `~/Library/Logs/mac2mqttd.error.log`. |
| Log shows “No route to host” although the broker is reachable | macOS is blocking local network access: System Settings → Privacy & Security → **Local Network** → enable `mac2mqttd`. macOS asks for this once whenever the service lives in a new place (e.g. after moving to 0.14). |
| “Another mac2mqttd instance is already running” | A service is already running; nothing to do. If in doubt: `pgrep -fl mac2mqttd`. |
| The app won't open after downloading | The app is not notarized: open it once via right-click → **Open** (or allow it in System Settings → Privacy & Security). |

## Contributing

Pull requests are welcome. The GitHub Action builds every PR as a universal app; the result is available as an artifact for testing.

## License

MIT – see [LICENSE](LICENSE).
