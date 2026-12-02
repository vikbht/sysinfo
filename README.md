# SysInfo Wi-Fi

A lightweight, native macOS menu bar utility (`LSUIElement`, zero third-party dependencies) that surfaces real-time Wi-Fi RF health, link speed, live throughput, and gateway/internet ping latency directly from the macOS menu bar.

Built with **Swift 6**, **SwiftUI**, **CoreWLAN**, **SystemConfiguration**, and **BSD sockets** (`getifaddrs`), compiling to a lightweight native Apple Silicon/macOS app bundle.

---

## Screenshots

| Dark Mode (Stacked Throughput) | Degradation Alert & Jitter/Loss | Light Mode (RSSI Readout) |
| :---: | :---: | :---: |
| <img src="./docs/screenshots/dashboard-dark.png" alt="SysInfo Wi-Fi Dark Mode Popover" width="270" /> | <img src="./docs/screenshots/degraded-dark.png" alt="SysInfo Wi-Fi Degradation Alert" width="270" /> | <img src="./docs/screenshots/dashboard-light.png" alt="SysInfo Wi-Fi Light Mode Popover" width="270" /> |

| Settings | Mesh Nodes Configuration |
| :---: | :---: |
| <img src="./docs/screenshots/settings-dark.png" alt="SysInfo Wi-Fi Settings" width="270" /> | <img src="./docs/screenshots/mesh-nodes-dark.png" alt="SysInfo Wi-Fi Mesh Nodes" width="270" /> |

---

## Features

- **Configurable Menu Bar Readout** — Uses monospaced digits to prevent toolbar jitter, with 6 display modes:
  - `Icon + Signal (RSSI)` *(default, e.g. `-52 dBm`)*
  - `Icon + Link Speed` *(e.g. `866 Mbps`)*
  - `Icon + SNR` *(e.g. `SNR 38 dB`)*
  - `Live ↓/↑ Speed` *(compact stacked two-line template readout: `↓12.5M` over `↑450K`)*
  - `Icon + Internet Ping` *(e.g. `14 ms`)*
  - `Icon Only` *(dynamic 3-arc signal strength SF Symbol)*
- **RF & PHY Diagnostics**
  - Signal strength (**RSSI** in dBm), **Noise Floor** (dBm), derived **SNR** (dB), and weighted **Quality %** (`Excellent / Good / Fair / Weak`)
  - Negotiated **Tx Link Speed** (Mbps), **Wi-Fi generation** (`Wi-Fi 4` through `Wi-Fi 7`), frequency band (`2.4 / 5 / 6 GHz`), channel number, channel width (`20 / 40 / 80 / 160 / 320 MHz`), and security mode (`WPA3 Personal`, `WPA2 Enterprise`, etc.)
- **Live Throughput** — Real-time download (`↓`) and upload (`↑`) byte rates sampled directly from the active Wi-Fi interface counters (`en0`)
- **Gateway & Internet Ping Latency, Jitter & Packet Loss** — Concurrent, non-blocking ICMP monitoring to both your default router and a configurable internet target (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`, or custom host) with rolling 30-sample jitter (`±ms`), packet loss %, and automatic root-cause alerts (**Wi-Fi / Router Lag** vs. **Upstream / ISP Slowdown** vs. **No Internet / Router Unreachable**), surfaced via a menu bar `wifi.exclamationmark` indicator, popover alert banner, and tinted latency tiles
- **On-Demand Speed & Bufferbloat Test** — One-click native `/usr/bin/networkQuality -c` test reporting download/upload Mbps and Apple RPM responsiveness (`High / Medium / Low`)
- **Mesh Node Friendly Names & BSSID Derivation** — Map your mesh nodes' printed base MAC IDs to human-readable names (e.g., `Living Room`, `Office`, `Upstairs`) with automatic matching of derived 2.4/5/6 GHz radio BSSIDs (LAA bit & last-octet offsets) and one-click `"Use Current"` capture
- **60-Second Live Sparkline** — Dual-series Signal vs. Noise canvas chart to spot interference spikes and dropouts at a glance
- **Network Details & One-Click Diagnostics** — Local IPv4, Router IP, interface name, BSSID, and a `Copy Diagnostics` button for troubleshooting
- **Power-Aware & Native** — Automatically pauses polling on system sleep (`NSWorkspace.willSleepNotification`), refreshes immediately on network changes (`NWPathMonitor`), and supports **Launch at Login** (`SMAppService`)

---

## Requirements

- **macOS 14.0 (Sonoma) or later**
- **Swift 6.0+** (via Xcode or macOS Command Line Tools)

---

## Quick Start

```bash
# Clone the repository
git clone https://github.com/vikbht/sysinfo.git
cd sysinfo

# Build and assemble dist/SysInfoWiFi.app (release, ad-hoc signed)
./Scripts/build-app.sh

# Launch the menu bar utility
open dist/SysInfoWiFi.app
```

### Installing Permanently

Copy the built app bundle into `/Applications` and enable **Launch at Login** inside the popover's Settings panel (gear icon):

```bash
cp -R dist/SysInfoWiFi.app /Applications/
open /Applications/SysInfoWiFi.app
```

---

## Running Tests

```bash
# With full Xcode installed
swift test

# With macOS Command Line Tools only
swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

---

## Privacy & macOS Location Permission

Starting with macOS 14 Sonoma, Apple redacts Wi-Fi **SSID** and **BSSID** from `CoreWLAN` unless the running `.app` bundle has **Location Services** permission.

- **Works out of the box (no permissions required):** RSSI, noise floor, SNR, quality %, Tx link speed, Wi-Fi generation, band/channel/width, security mode, live throughput, local IP, gateway IP, and Gateway/Internet ping latency.
- **Optional SSID/BSSID unlock:** Click **Unlock** in the popover header (or **Request Permission** in Settings) to grant Location Services solely for displaying the network name and access point BSSID. No location data is stored or transmitted.

---

## Project Structure

```text
sysinfo/
├── Package.swift                                  # SwiftPM manifest (SysInfoWiFiCore, SysInfoWiFi, Tests)
├── Resources/
│   └── Info.plist                                 # LSUIElement=true, Location usage description
├── Scripts/
│   └── build-app.sh                               # Release build, .app bundle assembly & ad-hoc signing
├── Sources/
│   ├── SysInfoWiFiCore/
│   │   ├── Models/
│   │   │   └── WiFiModels.swift                   # Snapshot, quality scoring, formatters, diagnostics
│   │   └── Services/
│   │       ├── AppState.swift                     # @Observable coordinator, scheduler, sleep/path handling
│   │       ├── WiFiMonitor.swift                  # CoreWLAN interface reader
│   │       ├── ThroughputMonitor.swift            # getifaddrs AF_LINK byte counter deltas
│   │       ├── NetworkInfoProvider.swift          # Local IPv4 & SCDynamicStore gateway lookup
│   │       ├── PingMonitor.swift                  # Async concurrent ICMP latency probes
│   │       └── LocationAuthManager.swift          # Optional CoreLocation SSID/BSSID authorization
│   └── SysInfoWiFi/
│       ├── SysInfoWiFiApp.swift                   # MenuBarExtra (.window style) app entry point
│       └── Views/
│           ├── MenuBarLabelView.swift             # Dynamic SF Symbol + monospaced readout
│           ├── PopoverView.swift                  # Main metrics dashboard, latency strip & footer
│           ├── SignalSparklineView.swift          # 60-sample Signal vs. Noise Canvas chart
│           └── SettingsView.swift                 # Inline display mode, poll rate, ping & login settings
└── Tests/
    └── SysInfoWiFiTests/
        └── SysInfoWiFiCoreTests.swift             # Unit tests for scoring, throughput, ping & formatting
```

For an in-depth technical overview of data flow, concurrency, macOS API choices, and design trade-offs, see [ARCHITECTURE.md](./ARCHITECTURE.md).

For planned features and release milestones, see [ROADMAP.md](./ROADMAP.md) or browse [GitHub Milestones](https://github.com/vikbht/sysinfo/milestones).
