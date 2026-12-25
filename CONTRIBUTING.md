# Contributing to Vitals

Contributions, Apple Silicon sensor updates, fan curve improvements, and relay enhancements are welcome.

## Project Lineage & Licensing

Vitals is a streamlined, pure-SwiftPM fork of [Stats](https://github.com/exelban/stats) by Serhiy Mytrovtsiy (branched from upstream commit `e10ebfc7`), released under the **MIT License** ([LICENSE](LICENSE)).

- Preserve upstream copyright notices in [LICENSE](LICENSE) and existing source headers.
- See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for full upstream attribution and a summary of changes.

## Local Development & Testing

Requires macOS 14 (Sonoma)+ on Apple Silicon and Apple Command Line Tools (`swift` 6.0+, no full Xcode IDE required). Docker is used for testing the optional Go relay in `relay/`.

```bash
# Run macOS Swift Testing suite
swift test

# Build dist/Vitals.app locally
./scripts/build-app.sh

# Run optional Go relay unit tests inside Docker
docker run --rm -v "$PWD/relay:/src" -w /src golang:1.23-alpine go test -v ./...
```

## Engineering Guidelines

- **Zero external Swift dependencies**: Keep `Package.swift` free of third-party Swift packages and rely on Apple frameworks (`IOKit`, `IOReport`, `Metal`, `SQLite3`, `ServiceManagement`).
- **Zero external Go dependencies**: Keep `relay/` standard-library Go only.
- **SMC fan helper safety**: Keep `VitalsSMCHelper` strictly scoped to bounded fan IDs and RPMs; never add arbitrary command execution or shell calls in the privileged helper. Always restore automatic macOS fan control on sleep and app termination.
- **Zero phone-home by default**: All outbound networking in `RelayBridge` must remain strictly opt-in (off by default) and target only the user-configured relay URL.
- **Privacy gate**: Never commit `.env` files, tokens, Tailscale hostnames/IPs, personal paths, or build outputs (`dist/`, `.build/`).
