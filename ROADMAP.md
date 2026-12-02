# Product Roadmap

This roadmap tracks planned enhancements for **SysInfo Wi-Fi**. Each item is linked to a corresponding [GitHub Issue](https://github.com/vikbht/sysinfo/issues) and organized into release [Milestones](https://github.com/vikbht/sysinfo/milestones).

---

## Shipped — `v1.0`
- [x] Native Swift + SwiftUI macOS menu bar utility (`LSUIElement`, zero external dependencies)
- [x] Real-time RF metrics: Signal (RSSI), Noise Floor, SNR, Quality %, Tx Link Speed, Wi-Fi 4–7 PHY mode, band/channel/width, security
- [x] 6 configurable menu bar display modes with monospaced readouts
- [x] Live download/upload throughput monitoring (`en0`)
- [x] Concurrent Gateway & Internet ICMP ping latency monitoring
- [x] 60-second live Signal vs. Noise sparkline chart
- [x] Privacy-aware Location Services SSID/BSSID unlock, redacted clipboard diagnostics, and Hardened Runtime signing
- [x] Mesh Node friendly names with automatic derived 2.4/5/6 GHz BSSID matching (`MeshNodesView`)
- [x] Smoothed 5-probe median & outlier-trimmed jitter alerts with configurable Alert Sensitivity (`Relaxed / Balanced / Strict`)

---

## [`v1.1` — Core Telemetry](https://github.com/vikbht/sysinfo/milestone/1)
Focused on deeper latency diagnostics, native speed testing, multi-mode charting, and 64-bit counter precision.

| Issue | Feature | Area | Status |
| --- | --- | --- | --- |
| [#1](https://github.com/vikbht/sysinfo/issues/1) | **Ping Jitter & Packet Loss %** — Rolling 30-sample window for Gateway and Internet pings showing avg RTT, jitter (±ms), loss %, and root-cause degradation alerts | `telemetry` | **Shipped** |
| [#2](https://github.com/vikbht/sysinfo/issues/2) | **On-Demand Speed & Bufferbloat Test (`networkQuality`)** — Native `/usr/bin/networkQuality -c` integration measuring Mbps and Apple RPM responsiveness | `telemetry` | **Shipped** |
| [#3](https://github.com/vikbht/sysinfo/issues/3) | **Switchable 60s Sparkline Modes** — Pill tabs to switch chart between Signal/Noise, Throughput (↓/↑), and Ping Latency | `telemetry`, `ux` | Planned |
| [#4](https://github.com/vikbht/sysinfo/issues/4) | **64-Bit Throughput Counters (`NET_RT_IFLIST2`)** — Upgrade from 32-bit `if_data` to `if_data64` via `sysctl` to eliminate 4 GB wrap-around dips | `telemetry` | Planned |

---

## [`v1.2` — Diagnostics & Power Features](https://github.com/vikbht/sysinfo/milestone/2)
Focused on Wi-Fi troubleshooting, roaming visibility, and opt-in health alerts without compromising battery or privacy.

| Issue | Feature | Area | Status |
| --- | --- | --- | --- |
| [#5](https://github.com/vikbht/sysinfo/issues/5) | **On-Demand Channel Congestion Scanner** — Manual `CWInterface.scanForNetworks` view grouping nearby APs across 2.4 / 5 / 6 GHz channels | `diagnostics` | Planned |
| [#6](https://github.com/vikbht/sysinfo/issues/6) | **Roaming, Band Downgrade & Disconnect Event Log** — In-memory timeline of BSSID roams, 5 GHz → 2.4 GHz fallbacks, disconnects, and ping spikes | `diagnostics` | Planned |
| [#7](https://github.com/vikbht/sysinfo/issues/7) | **Local VPN Tunnel Detection Badge** — Local `utun*`/routing inspection (zero external calls) showing a subtle `VPN` indicator in the header | `diagnostics`, `ux` | Planned |
| [#8](https://github.com/vikbht/sysinfo/issues/8) | **Optional Threshold Alerts** — Opt-in local macOS notifications with cooldown for low RSSI, high packet loss, or Wi-Fi drops | `diagnostics`, `ux` | Planned |

---

## [`v1.3` — macOS Polish & Distribution](https://github.com/vikbht/sysinfo/milestone/3)
Focused on native visual polish and automated builds/releases.

| Issue | Feature | Area | Status |
| --- | --- | --- | --- |
| [#9](https://github.com/vikbht/sysinfo/issues/9) | **Custom Native macOS App Icon (`.icns`)** — Multi-resolution squircle icon for `/Applications`, Spotlight, and Login Items | `ux` | **Shipped** |
| [#10](https://github.com/vikbht/sysinfo/issues/10) | **Compact Stacked Dual-Line Throughput Label** — Two-row `↓` over `↑` menu bar readout using half the horizontal toolbar width | `ux` | **Shipped** |
| [#11](https://github.com/vikbht/sysinfo/issues/11) | **GitHub Actions CI & Universal Release Pipeline** — Automated PR testing and Universal (`arm64` + `x86_64`) tagged releases | `distribution` | **Shipped** |
