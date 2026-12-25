# Security & Privacy Policy

## Local Telemetry & Zero Phone-Home

- By default, Vitals makes **zero outbound network requests**. All CPU, GPU, RAM, temperature, disk, battery, and fan telemetry stays strictly local on your Mac.
- Enabling **Tailscale Relay** in Settings is completely opt-in; bearer tokens (`relay_token`) are automatically stripped when exporting `Vitals.plist`.

## Privileged SMC Fan Helper

- Passive hardware monitoring requires zero elevated privileges.
- Active fan speed and curve control installs a minimal local helper (`/Library/PrivilegedHelperTools/com.mryoshq.vitals.smc-helper`) on demand. Its XPC protocol is strictly scoped to bounded SMC fan mode and RPM writes and exposes zero arbitrary execution surface.
- Fans automatically revert to macOS automatic control on sleep, app quit, and helper uninstall.

## Self-Hosted Relay Security (`relay/`)

- Both `vitals-relay` (`127.0.0.1:8787`) and `vitals-ntfy` (`127.0.0.1:8788`) bind strictly to loopback and are intended to be exposed only inside a private Tailscale tailnet via `tailscale serve`.
- Remote fan presets (`Auto | Curve | Turbo`) are **off by default** in Vitals Settings, require a separate server-side `VITALS_CONTROL_TOKEN`, reject unknown actions, and expire queued commands after `60s`.
- Private `ntfy` runs with `NTFY_AUTH_DEFAULT_ACCESS=deny-all` and `NTFY_ENABLE_SIGNUP=false`.

## Reporting a Vulnerability

Please open a private security advisory on GitHub at https://github.com/mryoshq/vitals/security/advisories/new or open an issue without including tokens or private network details.
