# Acknowledgments & Fork Lineage

## Upstream Project

**Vitals** is a modified fork of **[Stats](https://github.com/exelban/stats)**, created and maintained by **Serhiy Mytrovtsiy** and the Stats contributors, released under the **MIT License** ([LICENSE](LICENSE)).

- **Upstream Repository**: https://github.com/exelban/stats
- **Fork Base Commit**: `e10ebfc7` (`2026-12-24`)
- **Fork Date**: `2026-12-24`

All credit for the foundational macOS system telemetry readers (CPU, GPU, RAM, Sensors, SMC, Disk, Network, Battery, Bluetooth, Clock) and menu bar widget architecture belongs to Serhiy Mytrovtsiy and upstream Stats contributors.

## Summary of Modifications in Vitals

- **Pure SwiftPM Build (No Xcode Required)**: Converted the Xcode workspace into a standalone 14-target `Package.swift` with unified `CVitalsBridge` (`IOReport`, `IOHID`, NVMe SMART) and Swift Testing unit suites (`swift test`).
- **Native macOS `SQLite3` History Store**: Replaced upstream static LevelDB C++ archives with a lightweight native `SQLiteKVStore` backed by macOS's built-in `libsqlite3`.
- **De-Bloated & Zero Cloud Phone-Home**: Removed upstream cloud remote/MQTT telemetry, donation/support popups, custom updater endpoints, WidgetKit/Xcode extensions, and legacy `LaunchAtLogin` helpers.
- **Active Sensor-Based Fan Curves**: Extended fan controls (`Auto | Manual | Curve | Off | Turbo`) with configurable linear sensor-driven RPM curves (`Start °C` / `Max °C`), 75 RPM hysteresis deadband, and automatic macOS `Auto` restoration on sleep and app exit.
- **Optional Self-Hosted Tailscale Relay & Private `ntfy` Stack (`relay/`)**: Added an opt-in zero-dependency Go 1.23 relay server + mobile-first iPhone PWA + private `ntfy` alerting Docker Compose stack bound strictly to `127.0.0.1` for Tailscale Serve HTTPS.

## Optional Companion Open-Source Software

- **[ntfy](https://github.com/binwiederhier/ntfy)** (`binwiederhier/ntfy:v2.11.0`, Apache-2.0 / GPL-2.0) — Optional self-hosted push notification container referenced in `relay/docker-compose.yml`.
- **[QuotaBar](https://github.com/mryoshq/quotabar)** (MIT License) — Optional companion app that can stream AI quota metrics to the same Vitals relay.
