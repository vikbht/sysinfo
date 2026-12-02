# Architecture

This document describes the system architecture, module boundaries, macOS framework integrations, concurrency model, security posture, and design decisions behind **SysInfo Wi-Fi**.

---

## 1. Design Principles

1. **Zero External Dependencies** — Built exclusively on Apple platform frameworks (`CoreWLAN`, `CoreLocation`, `SystemConfiguration`, `Network`, `ServiceManagement`, `SwiftUI`, `AppKit`, and BSD `Darwin`) for minimal supply-chain risk, fast builds, and a lightweight native binary.
2. **Core / UI Separation** — All domain models, statistical health evaluation, MAC matching, and telemetry services live in the testable library target `SysInfoWiFiCore`, while the `SysInfoWiFi` executable target owns only SwiftUI presentation and app lifecycle.
3. **Non-Blocking Telemetry** — Fast synchronous reads (`CoreWLAN`, `getifaddrs`, `SCDynamicStore`) update the UI immediately, while network-bound ICMP ping probes and on-demand `networkQuality` speed tests run in isolated async tasks so UI frames and RF polling never stall.
4. **Power, Signal-to-Noise & Privacy Respectful** — Polling automatically pauses on system sleep, debounces `NWPathMonitor` flaps, filters transient Wi-Fi scan blips via statistical smoothing, and degrades gracefully when macOS Location Services is not granted.

---

## 2. High-Level System Overview

```mermaid
flowchart LR
    subgraph OS["macOS System Frameworks & Built-in Tools"]
        CW["CoreWLAN<br/>(CWInterface)"]
        IF["Darwin getifaddrs<br/>(AF_LINK / AF_INET)"]
        SC["SystemConfiguration<br/>(SCDynamicStore)"]
        NW["Network<br/>(NWPathMonitor)"]
        ICMP["/sbin/ping<br/>(ICMP Echo)"]
        NQ["/usr/bin/networkQuality<br/>(Throughput + RPM)"]
        CL["CoreLocation<br/>(CLLocationManager)"]
        SM["ServiceManagement<br/>(SMAppService)"]
    end

    subgraph Core["SysInfoWiFiCore (Library)"]
        WM["WiFiMonitor"]
        TM["ThroughputMonitor"]
        NI["NetworkInfoProvider"]
        PM["PingMonitor"]
        ST["SpeedTestMonitor"]
        LA["LocationAuthManager"]
        PH["PingHistoryTracker<br/>(5-Probe Median + Trimmed Jitter)"]
        MN["MeshNodeMatcher<br/>(Exact + Derived BSSIDs)"]
        AS["AppState (@MainActor @Observable)<br/>+ 60-Sample Ring Buffer"]
    end

    subgraph UI["SysInfoWiFi (SwiftUI App)"]
        MB["MenuBarLabelView<br/>(+ Stacked Retina Renderer)"]
        PV["PopoverView<br/>(+ Health Alert Banner)"]
        SP["SignalSparklineView (Canvas)"]
        SV["SettingsView"]
        MV["MeshNodesView"]
    end

    CW --> WM
    IF --> TM
    IF --> NI
    SC --> NI
    ICMP --> PM
    NQ --> ST
    CL --> LA
    NW --> AS
    SM --> AS

    WM --> AS
    TM --> AS
    NI --> AS
    PM --> PH --> AS
    ST --> AS
    LA --> AS
    MN --> AS

    AS --> MB
    AS --> PV
    PV --> SP
    PV --> SV
    PV --> MV
```

---

## 3. Target & Module Breakdown

### `SysInfoWiFiCore` (Library Target)

| Component | File | Responsibility |
| --- | --- | --- |
| Domain Models & Health Engine | `Models/WiFiModels.swift` | Immutable `Sendable` snapshots (`WiFiSnapshot`, `ThroughputSample`, `LatencySnapshot`, `SpeedTestResult`, `SignalHistoryPoint`), `SignalQuality` scorer, `AlertSensitivity` presets, `PingHistoryTracker` (rolling 30-sample stats + root-cause diagnosis), `TextSanitizer`, `MenuBarDisplayMode`, `ByteRateFormatter`, and diagnostics serializer. |
| Mesh Node Matching | `Models/MeshNode.swift` | `MeshNode` persistence model, flexible MAC address normalizer (`aa:bb:...`, `aa-bb-...`, `aabb...`), and `MeshNodeMatcher` resolving live BSSIDs via exact match or vendor-derived radio BSSID heuristics (LAA bit flips, upper-nibble masks, 24-bit NIC offsets). |
| Wi-Fi RF Telemetry | `Services/WiFiMonitor.swift` | Queries `CWWiFiClient.shared().interface()` for power state, connection state, RSSI, noise floor, Tx link rate, channel number/band/width, PHY mode (`802.11a`–`802.11be`), security, and sanitized SSID/BSSID. |
| Throughput Telemetry | `Services/ThroughputMonitor.swift` | Samples `if_data.ifi_ibytes` / `ifi_obytes` via `getifaddrs` (`AF_LINK`) on the active Wi-Fi interface and computes bytes/sec deltas using monotonic `ProcessInfo.processInfo.systemUptime`. Guards against counter wrap-around and interface switches. |
| Network Addressing | `Services/NetworkInfoProvider.swift` | Resolves the active interface's IPv4 address via safe unaligned `sockaddr_in` reads and validates the default router/gateway IP from `SCDynamicStore` via `inet_pton(AF_INET)`. |
| Latency Probing | `Services/PingMonitor.swift` | Executes concurrent Gateway and Internet ICMP echo probes via `/sbin/ping -c 1 -n -W <ms> -t 2 -- <host>` with strict host validation, cleared environment, 8 KB output cap, locked launch/cancel coordination, and DNS-hang watchdog timer. |
| On-Demand Speed Test | `Services/SpeedTestMonitor.swift` | Runs macOS's native `/usr/bin/networkQuality -c -M 15` asynchronously with cleared environment, 64 KB output cap, watchdog timer, and JSON parser supporting both legacy `responsiveness` and per-direction `dl_responsiveness`/`ul_responsiveness` RPM fields. |
| Location Permission | `Services/LocationAuthManager.swift` | Wraps `CLLocationManager` (configured with minimal `kCLLocationAccuracyThreeKilometers` accuracy) to track authorization status and trigger either the system prompt or System Settings deep link. |
| State Coordinator | `Services/AppState.swift` | `@MainActor @Observable` single source of truth managing persisted `UserDefaults` settings (including mesh nodes and alert sensitivity), adaptive polling, 300ms-debounced `NWPathMonitor`, sleep/wake pause, 60-point sparkline buffer, 30-sample `PingHistoryTracker`, and `SMAppService` Launch at Login. |

### `SysInfoWiFi` (Executable Target)

| Component | File | Responsibility |
| --- | --- | --- |
| App Entry | `SysInfoWiFiApp.swift` | Declares a `MenuBarExtra` scene using `.menuBarExtraStyle(.window)` and injects `AppState` and `PopoverUIState`. |
| Menu Bar Item | `Views/MenuBarLabelView.swift` | Renders a variable-value `wifi` SF Symbol (`wifi.exclamationmark` with amber/red palette accent when degraded) alongside the chosen monospaced readout, or composites a single 2× Retina template `NSImage` (`StackedThroughputImageRenderer`) for compact stacked `↓ / ↑` throughput. |
| Popover Dashboard | `Views/PopoverView.swift` | Renders the 344px macOS popover: header with quality score, PHY badge & matched mesh node pill; contextual root-cause health alert banner; 2×2 RF/throughput grid; tinted Gateway & Internet latency strip with jitter/loss; on-demand Speed Test panel; 60s sparkline; network details with full BSSID & mesh node row; and footer actions. |
| Live Sparkline | `Views/SignalSparklineView.swift` | Lightweight SwiftUI `Canvas` plotting RSSI (blue) and noise floor (orange) from `-100 dBm` to `-35 dBm` with dashed reference guides. |
| Inline Settings | `Views/SettingsView.swift` | In-popover preferences view (menu bar style, poll interval, buffered ping host + presets, 3-way Alert Sensitivity, Mesh Nodes launcher, Location status, Launch at Login). |
| Mesh Nodes Config | `Views/MeshNodesView.swift` | Dedicated in-popover configuration screen for adding, editing, and removing mesh nodes with one-click `"Use Current"` BSSID capture and derived-BSSID matching toggle. |

---

## 4. Data Flow & Refresh Cycle

```mermaid
sequenceDiagram
    participant Timer as Polling Loop / Debounced NWPathMonitor
    participant State as AppState (@MainActor)
    participant Local as CoreWLAN / getifaddrs / SCDynamicStore
    participant Ping as PingMonitor (Background Task)
    participant Tracker as PingHistoryTracker (30-Sample Window)
    participant UI as SwiftUI MenuBar & Popover

    Timer->>State: tick / debounced path change
    State->>Local: readCurrent(), sample(en0), readAddresses(en0)
    Local-->>State: RawWiFiReading, ThroughputSample, NetworkAddresses
    State->>State: Score RF quality, match MeshNode, append 60s sparkline
    State-->>UI: Publish updated WiFiSnapshot immediately

    alt pingEnabled && isConnected && no in-flight ping
        State->>Ping: Task { measure(gateway, internetHost) }
        par Concurrent ICMP Probes
            Ping->>Ping: /sbin/ping -- gateway (timeout 1200ms)
        and
            Ping->>Ping: /sbin/ping -- internetHost (timeout 1500ms)
        end
        Ping-->>State: Raw gatewayMs, internetMs
        State->>Tracker: record(..., sensitivity)
        Tracker-->>State: Smoothed LatencySnapshot + ConnectionHealthIssue
        State-->>UI: Patch latency, menu bar warning icon & alert banner
    end
```

---

## 5. Key Technical Decisions

### Signal Quality Scoring
Rather than relying solely on RSSI (which ignores RF interference), `SignalQuality.evaluate(rssi:snr:)` normalizes both metrics and combines them:
- **RSSI component (60% weight):** Linearly normalized across `[-92 dBm, -42 dBm]`.
- **SNR component (40% weight):** Linearly normalized across `[5 dB, 42 dB]`.
- **Thresholds:** `>= 75%` Excellent, `>= 55%` Good, `>= 35%` Fair, `< 35%` Weak.

### Smoothed Latency Health & Root-Cause Isolation (`PingHistoryTracker`)
Raw single-probe alerting causes false positives on Wi-Fi/mesh networks due to periodic macOS AWDL/AirDrop scans and mesh backhaul hops. `PingHistoryTracker` eliminates alert fatigue by:
- Evaluating RTT and relative baseline spikes against the **median of the last 5 probes** (requiring an established 8-sample baseline for relative spikes).
- Computing **outlier-trimmed recent jitter** over the last 10 probes (dropping the top 2 successive diffs — both edges of a single isolated spike — when `>= 5` diffs exist).
- Ignoring single stray ICMP drops and requiring repeated/consecutive timeouts before alerting.
- Comparing Gateway vs. Internet hop health to distinguish **Local Wi-Fi / Router Lag**, **Upstream / ISP Slowdown**, **No Internet Access**, and **Router Unreachable**, with user-selectable **Alert Sensitivity** (`Relaxed`, `Balanced`, `Strict`).

### Mesh Node MAC-to-BSSID Derivation (`MeshNodeMatcher`)
Mesh access points (Google/Nest WiFi, UniFi, Eero, Orbi, Deco, etc.) advertise multiple radio BSSIDs derived from a single printed base MAC ID. `MeshNodeMatcher` matches live BSSIDs in priority order:
1. **Exact MAC match** (normalized across `:`, `-`, and bare 12-hex formats).
2. **Derived radio BSSID match**: verifies matching OUI bytes `1..2`, a 24-bit NIC delta (`bytes[3..5]`) within `±15` (handling last-octet carry rollovers like `:fe → :01`), and byte `0` equality, IEEE LAA bit flip (`0x02`), or same unicast upper nibble (`f4 ↔ f6 ↔ fc`), selecting the closest match.

### Native Speed & Bufferbloat Testing (`/usr/bin/networkQuality`)
Uses macOS's built-in `/usr/bin/networkQuality -c -M 15` on demand (never in background polling) to report real Download/Upload Mbps and Apple's RPM responsiveness score with zero external libraries or third-party speed-test endpoints.

### Composite Retina Menu Bar Rendering (`StackedThroughputImageRenderer`)
SwiftUI's `MenuBarExtra` maps its label to `NSStatusBarButton`, which drops secondary `Image` views in an `HStack` and flattens `VStack` labels. In Live Throughput mode, `StackedThroughputImageRenderer` composites both the dynamic Wi-Fi symbol (`wifi` or `wifi.exclamationmark`) and right-aligned stacked `↓ / ↑` rates into a single concrete 2× Retina `NSBitmapImageRep` template `NSImage` (`isTemplate = true`), adapting cleanly to Light/Dark menu bars with zero width jitter.

### Swift 6 Concurrency & CommandLineTools Compatibility
- All models and service boundaries conform to Swift 6 `Sendable` checking; UI state updates are isolated to `@MainActor`.
- UI state uses the `Observation` framework (`@Observable` + `@Bindable`) rather than SwiftUI `@State` macro overloads, ensuring clean compilation with standalone macOS Command Line Tools as well as full Xcode.

### Bundle Packaging, CI & Universal Releases
- `Scripts/generate-icon.swift` renders a 10-resolution macOS squircle `Resources/AppIcon.icns` directly via CoreGraphics.
- `Scripts/build-app.sh` (Bash 3.2+ safe, supports `--universal` for `arm64 + x86_64` and custom `CODESIGN_IDENTITY`) assembles `dist/SysInfoWiFi.app` with `Resources/Info.plist` (`LSUIElement = true`) and signs with **Hardened Runtime** (`codesign --force --options runtime`).
- `.github/workflows/ci.yml` runs unit tests, release builds, `plutil -lint`, and `codesign --verify` on every push/PR; `.github/workflows/release.yml` publishes Universal `.zip` archives with `SHA256SUMS.txt` on `v*` tags.

### Security & Privacy Hardening
- **Subprocess Isolation (`PingMonitor`, `SpeedTestMonitor`)**: Strict IPv4 (`inet_pton`) / RFC-1123 host validation, `--` argument delimiter, cleared `process.environment = [:]`, capped stdout reads (8 KB / 64 KB), explicit pipe closure, locked launch/cancel coordination, and hard watchdog timers.
- **Input Sanitization & Buffering**: Strips control characters, newlines, and Unicode bidirectional override scalars (`U+202E`, etc.) from untrusted SSID/BSSID values; validates DHCP gateway addresses via `inet_pton(AF_INET)`; buffers Settings ping host edits until explicit submission to prevent keystroke DNS leaks.
- **Minimal Privilege & Clipboard Hygiene**: Uses `kCLLocationAccuracyThreeKilometers` for `CLLocationManager`, redacts middle BSSID octets in clipboard diagnostics (`a4:2b:8c:xx:xx:11`), and tags pasteboard writes with `org.nspasteboard.TransientType`.
- **Safe Memory & Event Debouncing**: Reads `sockaddr_in` via `UnsafeRawPointer.loadUnaligned(as:)` and debounces `NWPathMonitor` updates by 300ms.

---

## 6. Testing Strategy

11 unit & regression tests in `Tests/SysInfoWiFiTests/SysInfoWiFiCoreTests.swift` verify deterministic core behavior independent of live hardware:
- RSSI + SNR quality scoring boundaries and offline states
- Throughput byte-rate delta calculations, sub-50ms interval guarding, and counter wrap-around handling
- macOS `ping` output parsing (`time=... ms` and summary fallback), timeout handling, and strict IPv4/RFC-1123 host validation
- `NetworkInfoProvider` strict IPv4 validation
- `TextSanitizer` control/bidi stripping and default BSSID redaction in diagnostics reports
- `SpeedTestMonitor` JSON decoding (modern per-direction RPM and legacy RPM formats) and malformed payload rejection
- `PingHistoryTracker` false-positive immunity (isolated 95 ms spikes and single packet drops), sustained baseline spike detection, sensitivity presets, and all 4 root-cause health diagnoses
- `MeshNodeMatcher` MAC normalization, exact/derived matching (LAA flips, upper-nibble masks, 24-bit NIC rollovers), and `AppState` JSON persistence
- All 6 menu bar display formatters and diagnostics clipboard report generation
