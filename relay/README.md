# Vitals Relay + Private ntfy (Tailscale-Only Stack)

Self-hosted, `$0/yr`, zero-public-port companion stack for **Vitals** and **QuotaBar**.

## Architecture

- **`vitals-relay`** (Go 1.23 stdlib single static binary, `< 15 MB` RAM): receives live snapshots from Vitals (`3s`) and QuotaBar (`1–3m`), keeps 2h high-res history, streams live Server-Sent Events (SSE) to your iPhone PWA, delivers opt-in remote fan presets (`Auto | Curve | Turbo`), and runs the alert engine.
- **`ntfy`** (`binwiederhier/ntfy` with `auth-default-access: deny-all`): strictly private authenticated push alerts over Tailscale HTTPS, using `upstream-base-url: https://ntfy.sh` for content-free Apple APNs wake pings on locked iPhones.
- **Zero public ports:** Both containers bind exclusively to `127.0.0.1` on your server and are exposed only inside your Tailnet via `tailscale serve`.

## Server Deployment (5 Minutes)

1. Copy or clone the `relay/` directory onto your Linux server (with Docker and Tailscale installed).
2. Enable **HTTPS Certificates** once in your Tailscale Admin Console (`DNS -> Enable HTTPS`).
3. Run setup:

```bash
cd relay
chmod +x setup.sh
./setup.sh
```

4. Expose both services strictly inside your Tailnet:

```bash
tailscale serve --bg --https=443 http://127.0.0.1:8787
tailscale serve --bg --https=8443 http://127.0.0.1:8788
```

5. Configure your devices:
   - **Mac (Vitals -> Settings -> Relay):** paste `https://<your-server>.<your-tailnet>.ts.net` and `VITALS_INGEST_TOKEN` from `.env`. Toggle **Allow remote fan control** only if you want Auto/Curve/Turbo buttons on your iPhone.
   - **Mac (QuotaBar -> Settings -> Tailscale Relay):** paste the same Relay URL and `VITALS_INGEST_TOKEN`.
   - **iPhone Dashboard:** ensure Tailscale VPN is on, open `https://<your-server>.<your-tailnet>.ts.net` in Safari, tap **Share -> Add to Home Screen**.
   - **iPhone Alerts:** install the free **ntfy** iOS app, add server `https://<your-server>.<your-tailnet>.ts.net:8443` with your `.env` credentials, and subscribe to your `NTFY_TOPIC`. Tap **Controls -> Send test alert** in the Vitals PWA to verify background push.

## Default Alerts

| Alert | Trigger | Hysteresis / Cooldown |
| :--- | :--- | :--- |
| **Overheat** | CPU or GPU `>= 90°C` sustained `30s` | Resets at `< 85°C`, `15 min` cooldown |
| **Critical Memory** | macOS memory pressure `critical` sustained `30s` | `15 min` cooldown |
| **Low Battery** | Discharging and `<= 15%` | Clears on AC or `>= 25%` |
| **QuotaBar Low Quota** | Any Claude or Antigravity window `<= 20%` remaining | Once per reset window |
| **QuotaBar Reset** | Window refreshes after `<= 50%` remaining | Once per reset window |
