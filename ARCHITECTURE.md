# Architecture

This document describes the system architecture, module boundaries, macOS framework integrations, concurrency model, and design decisions behind **SysInfo Wi-Fi**.

---

## 1. Design Principles

1. **Zero External Dependencies** — Built exclusively on Apple platform frameworks (`CoreWLAN`, `CoreLocation`, `SystemConfiguration`, `Network`, `ServiceManagement`, `SwiftUI`, `AppKit`, and BSD `Darwin`) for fast builds, small binary footprint (~777 KB), and long-term maintainability.
2. **Core / UI Separation** — All domain models and system telemetry services live in the testable library target `SysInfoWiFiCore`, while the `SysInfoWiFi` executable target owns only SwiftUI presentation and app lifecycle.
3. **Non-Blocking Telemetry** — Fast synchronous reads (`CoreWLAN`, `getifaddrs`, `SCDynamicStore`) update the UI immediately, while network-bound ICMP ping probes run concurrently in isolated async tasks so UI frames and RF polling never stall.
4. **Power & Privacy Respectful** — Polling automatically pauses on system sleep, reacts to interface changes via `NWPathMonitor`, and degrades gracefully when macOS Location Services is not granted.

---

## 2. High-Level System Overview

```mermaid
flowchart LR
    subgraph OS["macOS System Frameworks"]
        CW["CoreWLAN<br/>(CWInterface)"]
        IF["Darwin getifaddrs<br/>(AF_LINK / AF_INET)"]
        SC["SystemConfiguration<br/>(SCDynamicStore)"]
        NW["Network<br/>(NWPathMonitor)"]
        ICMP["/sbin/ping<br/>(ICMP Echo)"]
        CL["CoreLocation<br/>(CLLocationManager)"]
        SM["ServiceManagement<br/>(SMAppService)"]
    end

    subgraph Core["SysInfoWiFiCore (Library)"]
        WM["WiFiMonitor"]
        TM["ThroughputMonitor"]
        NI["NetworkInfoProvider"]
        PM["PingMonitor"]
        LA["LocationAuthManager"]
        AS["AppState (@MainActor @Observable)<br/>+ 60-Sample Ring Buffer"]
    end

    subgraph UI["SysInfoWiFi (SwiftUI App)"]
        MB["MenuBarLabelView"]
        PV["PopoverView"]
        SP["SignalSparklineView (Canvas)"]
        SV["SettingsView"]
    end

    CW --> WM
    IF --> TM
    IF --> NI
    SC --> NI
    ICMP --> PM
    CL --> LA
    NW --> AS
    SM --> AS

    WM --> AS
    TM --> AS
    NI --> AS
    PM --> AS
    LA --> AS

    AS --> MB
    AS --> PV
    PV --> SP
    PV --> SV
```

---

## 3. Target & Module Breakdown

### `SysInfoWiFiCore` (Library Target)

| Component | File | Responsibility |
| --- | --- | --- |
| Domain Models | `Models/WiFiModels.swift` | Immutable `Sendable` value types (`WiFiSnapshot`, `ThroughputSample`, `LatencySnapshot`, `SignalHistoryPoint`), `SignalQuality` evaluator, `MenuBarDisplayMode`, `ByteRateFormatter`, and plaintext diagnostics serializer. |
| Wi-Fi RF Telemetry | `Services/WiFiMonitor.swift` | Queries `CWWiFiClient.shared().interface()` for power state, connection state, RSSI, noise floor, Tx link rate, channel number/band/width, PHY mode (`802.11a`–`802.11be`), security, SSID, and BSSID. |
| Throughput Telemetry | `Services/ThroughputMonitor.swift` | Samples `if_data.ifi_ibytes` / `ifi_obytes` via `getifaddrs` (`AF_LINK`) on the active Wi-Fi interface and computes bytes/sec deltas using monotonic `ProcessInfo.processInfo.systemUptime`. Guards against counter wrap-around and interface switches. |
| Network Addressing | `Services/NetworkInfoProvider.swift` | Resolves the active interface's IPv4 address via `getifaddrs` (`AF_INET`) and discovers the default router/gateway IP via `SCDynamicStore` (`State:/Network/Global/IPv4` and per-service IPv4 keys). |
| Latency Probing | `Services/PingMonitor.swift` | Executes concurrent Gateway and Internet ICMP echo probes via `/sbin/ping -c 1 -n -W <ms> -t 2 <host>` using `Process` + `terminationHandler` continuation with cancellation termination and strict host input validation. |
| Location Permission | `Services/LocationAuthManager.swift` | Wraps `CLLocationManager` delegate callbacks to track authorization status and trigger either the system consent prompt or System Settings deep link (`Privacy_LocationServices`). |
| State Coordinator | `Services/AppState.swift` | `@MainActor @Observable` single source of truth managing persisted `UserDefaults` preferences, adaptive polling loop, sleep/wake notifications, `NWPathMonitor` triggers, 60-point history buffer, and `SMAppService` Launch at Login. |

### `SysInfoWiFi` (Executable Target)

| Component | File | Responsibility |
| --- | --- | --- |
| App Entry | `SysInfoWiFiApp.swift` | Declares a `MenuBarExtra` scene using `.menuBarExtraStyle(.window)` and injects `AppState` and `PopoverUIState`. |
| Menu Bar Item | `Views/MenuBarLabelView.swift` | Renders a variable-value `wifi` SF Symbol (`0.34 / 0.68 / 1.0` or `wifi.slash`) alongside the selected monospaced metric readout. |
| Popover Dashboard | `Views/PopoverView.swift` | Renders the 344px macOS popover: header with quality score and SSID unlock action, 2×2 RF/throughput grid, Gateway & Internet latency strip, 60s sparkline, network details, and footer actions. |
| Live Sparkline | `Views/SignalSparklineView.swift` | Lightweight SwiftUI `Canvas` plotting RSSI (blue) and noise floor (orange) from `-100 dBm` to `-35 dBm` with dashed reference guides. |
| Inline Settings | `Views/SettingsView.swift` | In-popover preferences view (menu bar style, poll interval, ping toggle & host presets, Location permission status, Launch at Login) avoiding detached windows on an `LSUIElement` app. |

---

## 4. Data Flow & Refresh Cycle

```mermaid
sequenceDiagram
    participant Timer as Polling Loop / NWPathMonitor
    participant State as AppState (@MainActor)
    participant Local as CoreWLAN / getifaddrs / SCDynamicStore
    participant Ping as PingMonitor (Background Task)
    participant UI as SwiftUI MenuBar & Popover

    Timer->>State: tick / path changed
    State->>Local: readCurrent(), sample(en0), readAddresses(en0)
    Local-->>State: RawWiFiReading, ThroughputSample, NetworkAddresses
    State->>State: Compute SNR, Quality %, append to 60-sample ring buffer
    State-->>UI: Publish updated WiFiSnapshot immediately

    alt pingEnabled && isConnected && no in-flight ping
        State->>Ping: Task { measure(gateway, internetHost) }
        par Concurrent ICMP Probes
            Ping->>Ping: /sbin/ping gateway (timeout 1200ms)
        and
            Ping->>Ping: /sbin/ping internetHost (timeout 1500ms)
        end
        Ping-->>State: LatencySnapshot (gatewayMs, internetMs)
        State-->>UI: Patch snapshot.latency without resetting throughput window
    end
```

---

## 5. Key Technical Decisions

### Signal Quality Scoring
Rather than relying solely on RSSI (which ignores RF interference), `SignalQuality.evaluate(rssi:snr:)` normalizes both metrics and combines them:
- **RSSI component (60% weight):** Linearly normalized across `[-92 dBm, -42 dBm]`.
- **SNR component (40% weight):** Linearly normalized across `[5 dB, 42 dB]`.
- **Thresholds:** `>= 75%` Excellent, `>= 55%` Good, `>= 35%` Fair, `< 35%` Weak.

### Unprivileged ICMP Latency via `/sbin/ping`
Raw ICMP sockets on macOS require root privileges, and unprivileged `SOCK_DGRAM` ICMP sockets behave inconsistently across sandboxed/VPN configurations. Running `/sbin/ping -c 1 -n -W <ms> -t 2 <host>` asynchronously via `Process`:
- Requires no elevated privileges.
- Avoids reverse DNS lookups (`-n`) and bounds worst-case execution time (`-W` + `-t 2`).
- Runs gateway and internet probes concurrently via `async let`, throttled to at most once every `max(2s, pollInterval)` with non-overlapping task guards and clean process termination on sleep or cancellation.
- Strictly validates host strings (`PingMonitor.isValidHost`) before invocation to reject flags or shell metacharacters.

### Swift 6 Concurrency & CommandLineTools Compatibility
- All models and service boundaries strictly conform to Swift 6 `Sendable` checking; UI state updates are isolated to `@MainActor`.
- UI state uses the standard `Observation` framework (`@Observable` + `@Bindable`) instead of SwiftUI `@State` macro overloads, ensuring clean compilation with standalone macOS Command Line Tools as well as full Xcode.

### `.app` Bundle Packaging (`Scripts/build-app.sh`)
Running a raw SwiftPM executable does not register a bundle identifier (`CFBundleIdentifier`) or `Info.plist`, which prevents `LSUIElement` (Dock hiding), `CLLocationManager` consent prompts, and `SMAppService` Launch at Login from working. `Scripts/build-app.sh` wraps the release binary into a `dist/SysInfoWiFi.app` bundle signed with **Hardened Runtime** (`codesign --force --options runtime --sign -`) to block `DYLD_INSERT_LIBRARIES` injection and debugger attachment.

### Security & Privacy Hardening
- **Subprocess Isolation (`PingMonitor`)**: Validates hosts strictly as IPv4 (`inet_pton`) or RFC-1123 hostnames, passes `--` before the trimmed host argument, clears `process.environment = [:]`, caps stdout reads to 8 KB, closes both pipe ends cleanly, and enforces a hard wall-clock watchdog timer against stalled DNS lookups.
- **Input Sanitization & Buffering**: Strips control characters, newlines, and Unicode bidirectional override scalars (`U+202E`, etc.) from untrusted SSID/BSSID values; validates DHCP gateway addresses with `inet_pton(AF_INET)`; buffers Settings ping host edits until explicit submission so typing never leaks keystrokes over DNS.
- **Minimal Privilege & Clipboard Hygiene**: Configures `CLLocationManager` with `kCLLocationAccuracyThreeKilometers` (never requesting precise GPS), redacts middle BSSID octets in clipboard diagnostics (`a4:2b:8c:xx:xx:11`), and tags pasteboard entries with `org.nspasteboard.TransientType`.
- **Safe Memory & Event Debouncing**: Reads `sockaddr_in` via `UnsafeRawPointer.loadUnaligned(as:)` and debounces `NWPathMonitor` updates by 300ms to prevent event storms during network flaps.

---

## 6. Testing Strategy

Unit tests in `Tests/SysInfoWiFiTests/SysInfoWiFiCoreTests.swift` cover deterministic core logic independent of live hardware:
- RSSI + SNR quality scoring boundaries and offline states
- Throughput byte-rate delta calculations, sub-50ms interval guarding, and counter wrap-around handling
- macOS `ping` output parsing (`time=... ms` and summary fallback), timeout handling, and host input validation
- All 6 menu bar display formatters and diagnostics clipboard report generation
