# Changelog

All notable changes to **Vitals** are documented in this file.

## [1.2.0] - 2026-12-25
### Added
- **Actionable Private `ntfy` Alerts**: Push notifications now include `Click` and `Open Dashboard` action headers linking directly to the live Tailscale PWA, plus the top hot CPU or RAM process name right inside overheat and critical memory alerts.
- **Top Processes in iPhone PWA**: Streams top 5 CPU and RAM processes (basename-only `comm`, zero CLI args/secrets) every 12s when relay is enabled, with a compact `CPU | RAM` tab switcher in the PWA.
- **Offline Sleep Card (Service Worker)**: Added `relay/web/sw.js` and cached last-snapshot hydration so launching the Home Screen icon when your Mac is asleep shows a clean *"Mac asleep — last seen Xm ago"* state instead of a blank error.
- **AC vs. Battery Fan Profiles**: Added opt-in *Quiet fans on battery* automation that pauses active fan curves to silent macOS `Auto` on battery and restores `Curve` automatically when plugged back into AC.
- **Active Claude Session & Pace Warnings**: Relay and PWA now display QuotaBar's active Claude model, workspace folder, context `%`, and session cost, and forward early burn-pace `ntfy` warnings.
- **Local Persistent Code Signing**: `scripts/build-app.sh` now auto-detects a trusted local Login Keychain code signing cert and adds `--install-applications`.

## [1.1.0] - 2026-12-24
### Added
- Self-hosted zero-dependency Go 1.23 relay server + private `ntfy` Docker Compose stack (`relay/`) bound strictly to `127.0.0.1` for Tailscale Serve HTTPS.
- Mobile-first iPhone PWA (`light-dark()`, `@container`, `100dvh`, native `<dialog>`, SSE pausing when hidden, SVG thermal+CPU sparkline, fan presets, and QuotaBar cards).
- Opt-in `RelayBridge` telemetry publisher and remote fan preset execution (`Auto | Curve | Turbo`, off by default).
- Official Vitals macOS app icon, menu bar pulse template icons, README dark/light wordmarks, and iPhone `apple-touch-icon.png`.

## [1.0.0] - 2026-12-24
### Added
- Initial pure-SwiftPM fork of [exelban/stats](https://github.com/exelban/stats) with 0 external Swift packages, native macOS `SQLite3` KV store replacing static LevelDB, out-of-the-box `Temp CPU/GPU | GPU | CPU | RAM` menu bar defaults, active SMC fan control + sensor-based `Curve` mode, scoped XPC SMC helper, and Homebrew Cask distribution.
