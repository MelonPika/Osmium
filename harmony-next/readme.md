# Osmium for HarmonyOS NEXT

A native HarmonyOS client for the **Osmium** remote desktop and game streaming service, built with **ArkTS** and **ArkUI**.

This client talks to the official Osmium signaling service and Windows hosts using the real Osmium protocol — WSS signaling, UDP transport, AES-256-GCM encrypted media, and native video decoding. It is not a mock or a demo shell.

## Features

- **Real remote sessions** — device discovery, pairing, signaling, UDP hole punching, and authenticated session setup against official Osmium hosts.
- **Native streaming** — low-latency video inside the HarmonyOS native surface, with mouse, keyboard, touch, and clipboard input.
- **Real QR scanning** — camera preview and decoding through HarmonyOS Scan Kit, plus album recognition, manual device-code entry, and a system-scanner fallback.
- **Ten languages** — Simplified Chinese, Traditional Chinese, English, Japanese, Korean, French, German, Spanish, Russian, and Portuguese, switched instantly in-app.
- **Editable device name** — rename this HarmonyOS device in Settings; the new name is written to the local identity and synced to the account device list so sessions show it immediately.
- **HarmonyOS design** — HarmonyOS blue, light/dark themes, HarmonyOS Symbol icons, responsive phone / tablet / 2-in-1 layouts.
- **Liquid-glass dock** — a floating glass tab bar with spring motion, gesture-driven tab switching, and adjustable visual-effect levels.
- **Privacy first** — no credentials, session tokens, device secrets, or login state are bundled with the source or the build.

## Version

| Component | Version |
| --- | --- |
| Osmium core | 1.3.0.0 |
| Osmium Harmony NEXT Client | 1.0.1 |
| Build date | 2026-12-06 |

## Requirements

- HarmonyOS NEXT SDK **6.0.2 (API 22)** or newer
- HarmonyOS command-line build tools (hvigor)
- Node.js 18+

## Build

```bash
hvigorw assembleHap --mode module -p product=default -p module=entry@default --no-daemon
```

The unsigned package is written to:

```text
entry/build/default/outputs/default/entry-default-unsigned.hap
```

Sign it with your own HarmonyOS signing certificate and provisioning profile before installing. The prebuilt package in `package/` was signed for local testing; replace it with your own signature for distribution.

## Project layout

```text
AppScope/                     Application-level manifest and resources
entry/src/main/ets/
  common/                     Theme, icons, i18n, responsive layout
  components/                 Shared UI primitives and dock
  models/                     Account, device, session, and API models
  pages/                      Entry pages (index, session, scan, settings, about, language)
  services/                   Osmium API, device identity, session controller
  services/proto/             Real protocol implementation (wire, crypto, UDP, signaling)
  views/                      Home tab views
entry/src/main/resources/     Icons and static resources
docs/                         Protocol notes
package/                      Prebuilt signed HAP for local testing
```

## Security and privacy

- The repository contains **no** account credentials, access tokens, device secrets, host names, or device codes.
- Login state and pairing secrets are created at runtime and stored only in the application sandbox (HarmonyOS Preferences). Signing out or uninstalling removes them.
- The client connects to the official Osmium endpoints; no telemetry or third-party analytics are included.
- Never commit keystores, certificates, provisioning profiles, or `local.properties` to a public repository.

## Team

- **Osmium Team** — project maintainers — [github.com/OsmiumRemote](https://github.com/OsmiumRemote)
- **Xiaobocm** — core developer — [github.com/xiaobocm](https://github.com/xiaobocm)
- **CodeCubist** — team liaison — [github.com/CodeCubist](https://github.com/CodeCubist)

## License

MIT License. See the repository for details.

## Disclaimer

Osmium for HarmonyOS NEXT is a community client for the Osmium ecosystem. Use it only with hosts and accounts you own or are explicitly authorized to access.
