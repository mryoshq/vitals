<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/vitals-lockup-transparent-light-text.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/brand/vitals-lockup-transparent-dark-text.png">
    <img src="assets/brand/vitals-lockup-transparent-dark-text.png" width="380" alt="Vitals">
  </picture>
</p>

<p align="center">
  <strong>Lean, native macOS menu bar hardware telemetry &amp; active SMC fan control for Apple Silicon.</strong><br>
  Zero third-party packages. Zero cloud telemetry. Pure SwiftPM build.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-0d1117?style=flat-square" alt="macOS 14+ Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-Pure%20SwiftPM-1A7F37?style=flat-square" alt="Pure SwiftPM">
  <img src="https://img.shields.io/badge/Dependencies-0%20External-0d1117?style=flat-square" alt="Zero External Dependencies">
  <img src="https://img.shields.io/badge/License-MIT-1A7F37?style=flat-square" alt="MIT License">
</p>

---

## Showcase

<div align="center">
  <img alt="Vitals menu bar telemetry, active SMC fan curves, and Tailscale iPhone PWA with private ntfy alerts" src="assets/screenshots/vitals-showcase.png" width="880">
</div>

---

## Why Vitals?

Vitals is a streamlined, de-bloated fork of [exelban/stats](https://github.com/exelban/stats) built to replace **both** a menu bar system monitor and a separate fan control app in one lightweight native binary:

- **Ready out of the box**: Launches cleanly with dual CPU/GPU temperature stack (`Sensors`), `GPU %`, `CPU %`, and `RAM %` right in the menu bar.
- **Active Fan Control + Sensor Curves**: Control Apple Silicon fans (`Auto`, `Manual` constant RPM slider, `Curve` sensor-based automatic ramp with configurable Start/Max °C + hysteresis deadband, `Off`, `Turbo`, multi-fan sync, and opt-in **Quiet fans on battery** auto-switching). Fans automatically return to macOS automatic control on sleep and app exit.
- **Full Hardware Suite (Toggleable)**: CPU (P/E/S cores, frequency, top processes), GPU (IOReport render/tiler/utilization), RAM (pressure, swap, top processes), Sensors (SMC + Apple Silicon IOHID + IOReport watts + Fans), Disk (NVMe SMART + I/O), Network, Battery, Bluetooth, and World Clock.
- **Zero Bloat & Zero Phone-Home**: Removed upstream cloud SaaS/MQTT remote telemetry, donation popups, custom updater endpoints, WidgetKit/Xcode extensions, legacy LaunchAtLogin helpers, and static LevelDB C++ archives (replaced with native macOS `SQLite3`).
- **Optional Tailscale iPhone Dashboard & Private `ntfy` Alerts**: Opt-in self-hosted Go + Docker Compose relay (`relay/`) with zero-port-forwarding Tailscale HTTPS, live SSE mobile PWA with top CPU/RAM processes, QuotaBar active Claude session & limits, offline sleep card (Service Worker), opt-in remote fan presets (`Auto | Curve | Turbo`, off by default), and actionable private `ntfy` overheat/RAM/battery/quota alerts.
- **Compiles with Apple Command Line Tools Only**: No full `Xcode.app` required — builds cleanly with `swift build` and `swift test`.

---

## Install via Homebrew

```bash
brew tap mryoshq/tap
brew install --cask mryoshq/tap/vitals
```

Upgrade later:

```bash
brew upgrade --cask mryoshq/tap/vitals
```

> **Note (Ad-Hoc Signing):** Vitals is open-source and ad-hoc signed. If macOS Gatekeeper blocks first launch, clear the quarantine attribute once:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Vitals.app
> ```

---

## Active Fan Control & Curves

1. Click the temperature/sensors widget in the menu bar.
2. Under **Fans**, click **Install fan helper** and approve the native macOS administrator prompt once.
   - Installs a minimal, strictly scoped XPC helper (`/Library/PrivilegedHelperTools/com.mryoshq.vitals.smc-helper`) that only accepts bounded fan IDs and RPM values — zero arbitrary command execution.
3. Choose per-fan (or synchronized) mode:
   - **Auto**: Default macOS thermal management.
   - **Manual**: Constant RPM slider + Min / Max quick buttons.
   - **Curve**: Sensor-driven linear ramp (pick any sensor such as `Average CPU` or `Average GPU`, set `Start °C` and `Max °C`, with built-in 75 RPM hysteresis deadband).
   - **Off / Turbo**: Instant 0 RPM or Max RPM presets.
4. Uninstall the fan helper cleanly anytime from **Settings -> Uninstall fan helper** (automatically restores all fans to macOS Auto first).

---

## Self-Hosted Tailscale Relay & Private `ntfy` Alerts (Optional)

Monitor your Mac live from your iPhone over private Tailscale HTTPS and receive overheat, critical RAM pressure, low battery, and QuotaBar alerts via self-hosted private `ntfy` (`$0/yr`, zero public ports):

1. Deploy `relay/` on your Linux/Docker server with `./setup.sh` (see [`relay/README.md`](relay/README.md)).
2. Open **Vitals -> Settings -> Tailscale Relay**, enable **Enable live relay**, and enter your server's `https://<host>.ts.net` URL + `VITALS_INGEST_TOKEN`.
3. Optionally enable **Allow remote fan control** (off by default) to switch between `Auto`, `Curve`, and `Turbo` from your iPhone using your separate `VITALS_CONTROL_TOKEN`.

---

## Build From Source

Requires macOS 14+ (Apple Silicon) and Xcode Command Line Tools (`swift` 6.0+).

```bash
git clone https://github.com/mryoshq/vitals.git
cd vitals
swift test
./scripts/build-app.sh --install
```

To build release `.dmg`, `.zip`, `SHA256SUMS.txt`, and the Homebrew Cask formula:

```bash
./scripts/release.sh 1.2.0
```

---

## License, Attribution & Contributing

- **Upstream Origin**: Vitals is a streamlined fork of [Stats](https://github.com/exelban/stats) by **Serhiy Mytrovtsiy** (forked from commit `e10ebfc7`). See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for the full fork lineage and summary of modifications.
- **Contributing**: See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).
- **Security & Privacy**: See [SECURITY.md](SECURITY.md) for SMC helper scoping and Tailscale relay security details.
- **License**: Released under the [MIT License](LICENSE).
