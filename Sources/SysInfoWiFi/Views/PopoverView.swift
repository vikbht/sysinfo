import AppKit
import Observation
import SwiftUI
import SysInfoWiFiCore

enum PopoverPage: Equatable {
    case dashboard
    case settings
    case meshNodes(returnToSettings: Bool)
}

@MainActor
@Observable
final class PopoverUIState {
    var page: PopoverPage = .dashboard
    var copiedFeedback = false
    var draftPingHost = ""
    var pingHostError: String?

    // Mesh node editor state
    var editingNodeID: UUID?
    var draftNodeName = ""
    var draftNodeMAC = ""
    var meshNodeError: String?

    func resetMeshEditor() {
        editingNodeID = nil
        draftNodeName = ""
        draftNodeMAC = ""
        meshNodeError = nil
    }
}

struct PopoverView: View {
    @Bindable var state: AppState
    @Bindable var uiState: PopoverUIState

    var body: some View {
        VStack(spacing: 0) {
            switch uiState.page {
            case .dashboard:
                dashboardView
            case .settings:
                SettingsView(
                    state: state,
                    uiState: uiState,
                    onOpenMeshNodes: {
                        uiState.resetMeshEditor()
                        uiState.page = .meshNodes(returnToSettings: true)
                    },
                    onDone: {
                        uiState.page = .dashboard
                    }
                )
            case .meshNodes(let returnToSettings):
                MeshNodesView(
                    state: state,
                    uiState: uiState,
                    onBack: {
                        uiState.page = returnToSettings ? .settings : .dashboard
                    },
                    onDone: {
                        uiState.page = .dashboard
                    }
                )
            }
        }
        .frame(width: 344)
        .background(.regularMaterial)
    }

    private var dashboardView: some View {
        VStack(spacing: 0) {
            headerSection
            if state.snapshot.isConnected, state.pingEnabled, state.snapshot.latency.health.severity != .healthy {
                Divider()
                healthAlertBanner(issue: state.snapshot.latency.health)
            }
            Divider()
            metricsGridSection
            if state.pingEnabled {
                Divider()
                latencySection
            }
            Divider()
            speedTestSection
            Divider()
            SignalSparklineView(history: state.history, isConnected: state.snapshot.isConnected)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            Divider()
            networkDetailsSection
            Divider()
            footerSection
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(qualityColor(state.snapshot.quality))
                        .frame(width: 8, height: 8)

                    ssidTitleView

                    if let phy = state.snapshot.phyMode, state.snapshot.isConnected {
                        Text(phy)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                    }

                    if let matched = state.matchedMeshNode {
                        Text(matched.node.name)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.blue.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.blue)
                            .lineLimit(1)
                    }
                }

                Text(state.snapshot.channelSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 1) {
                Text(state.snapshot.isConnected ? "\(state.snapshot.qualityScore)%" : "—")
                    .font(.system(.callout, design: .default).weight(.semibold).monospacedDigit())
                Text(state.snapshot.quality.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(qualityColor(state.snapshot.quality))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private var ssidTitleView: some View {
        if !state.snapshot.isConnected {
            Text(state.snapshot.isPowerOn ? "Not Connected" : "Wi-Fi Off")
                .font(.headline)
                .lineLimit(1)
        } else if let ssid = state.snapshot.ssid, !ssid.isEmpty {
            Text(ssid)
                .font(.headline)
                .lineLimit(1)
        } else {
            HStack(spacing: 5) {
                Text("SSID Hidden")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Button("Unlock") {
                    state.requestLocationPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Grant Location Services permission so macOS allows reading the Wi-Fi SSID and BSSID.")
            }
        }
    }

    // MARK: - Connection Health Alert Banner

    private func healthAlertBanner(issue: ConnectionHealthIssue) -> some View {
        let isCritical = issue.severity == .critical
        let accent: Color = isCritical ? .red : .orange
        let iconName = isCritical ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(issue.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                if !issue.detail.isEmpty {
                    Text(issue.detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(accent.opacity(isCritical ? 0.14 : 0.11))
    }

    // MARK: - Core RF & Speed Metrics

    private var metricsGridSection: some View {
        let s = state.snapshot
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                metricCell(
                    title: "Signal (RSSI)",
                    badge: s.quality.signalTag,
                    badgeColor: qualityColor(s.quality),
                    value: s.rssi.map { "\($0) dBm" } ?? "—"
                )
                Divider()
                metricCell(
                    title: "Noise Floor",
                    badge: s.snr.map { "SNR \($0) dB" } ?? "SNR —",
                    badgeColor: .secondary,
                    value: s.noise.map { "\($0) dBm" } ?? "—"
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack(spacing: 0) {
                metricCell(
                    title: "Link Speed (Tx)",
                    badge: s.channelWidth ?? "",
                    badgeColor: .secondary,
                    value: s.transmitRateMbps.map { "\(Int($0.rounded())) Mbps" } ?? "—"
                )
                Divider()
                throughputCell(snapshot: s)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func metricCell(title: String, badge: String, badgeColor: Color, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if !badge.isEmpty {
                    Text(badge)
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(badgeColor)
                }
            }
            Text(value)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func throughputCell(snapshot: WiFiSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Live Throughput")
                .font(.caption)
                .foregroundStyle(.secondary)
            if snapshot.isConnected {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text("↓")
                            .foregroundStyle(.blue)
                        Text(ByteRateFormatter.formatDetailed(snapshot.throughput.downloadBytesPerSec))
                    }
                    HStack(spacing: 4) {
                        Text("↑")
                            .foregroundStyle(.orange)
                        Text(ByteRateFormatter.formatDetailed(snapshot.throughput.uploadBytesPerSec))
                    }
                }
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            } else {
                Text("—")
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Gateway & Internet Ping Latency

    private var latencySection: some View {
        let lat = state.snapshot.latency
        return HStack(spacing: 0) {
            latencyTile(
                title: "Gateway Ping",
                host: lat.gatewayHost ?? state.snapshot.gatewayIPv4 ?? "—",
                ms: lat.gatewayMs,
                stats: lat.gatewayStats
            )
            Divider()
            latencyTile(
                title: "Internet Ping",
                host: lat.internetHost,
                ms: lat.internetMs,
                stats: lat.internetStats
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func latencyTile(
        title: String,
        host: String,
        ms: Double?,
        stats: PingHopStats
    ) -> some View {
        let dotColor = hopHealthColor(stats.health)
        let isDegraded = stats.health == .degraded
        let isCritical = stats.health == .critical
        let valueText: String = {
            if let ms { return LatencySnapshot.formatMs(ms) }
            if stats.consecutiveTimeouts > 0 { return "Timeout" }
            return "—"
        }()

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(valueText)
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .foregroundStyle(isCritical ? .red : (isDegraded ? .orange : .primary))
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                if stats.sampleCount > 0 && stats.packetLossPercent >= 1 {
                    if let jitterStr = PingHopStats.formatJitter(stats.jitterMs) {
                        Text(jitterStr)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(host)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 2)
                    Text("\(Int(stats.packetLossPercent.rounded()))% loss")
                        .foregroundStyle(stats.packetLossPercent >= 20 ? .red : .orange)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .layoutPriority(2)
                } else {
                    Text(host)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if let jitterStr = PingHopStats.formatJitter(stats.jitterMs) {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(jitterStr)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
            }
            .font(.system(size: 10, design: .monospaced))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isCritical
                ? Color.red.opacity(0.11)
                : (isDegraded ? Color.orange.opacity(0.09) : Color.clear)
        )
    }

    // MARK: - On-Demand Speed & Bufferbloat Test (networkQuality)

    private var speedTestSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("Speed Test", systemImage: "speedometer")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                switch state.speedTestState {
                case .idle:
                    Button("Run") {
                        state.startSpeedTest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(!state.snapshot.isConnected)

                case .running:
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Testing…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button("Stop") {
                            state.cancelSpeedTest()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                case .completed:
                    Button("Re-run") {
                        state.startSpeedTest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(!state.snapshot.isConnected)

                case .failed:
                    Button("Retry") {
                        state.startSpeedTest()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(!state.snapshot.isConnected)
                }
            }

            switch state.speedTestState {
            case .completed(let result):
                HStack(spacing: 0) {
                    speedStat(label: "Download", value: SpeedTestResult.formatMbps(result.downloadMbps), color: .blue)
                    Divider().frame(height: 26)
                    speedStat(label: "Upload", value: SpeedTestResult.formatMbps(result.uploadMbps), color: .orange)
                    Divider().frame(height: 26)
                    speedStat(
                        label: "RPM (\(result.responsivenessRating))",
                        value: result.overallRPM.map { "\($0)" } ?? "—",
                        color: rpmColor(result.overallRPM)
                    )
                }
                .padding(.top, 2)

            case .failed(let message):
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)

            case .idle, .running:
                EmptyView()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func speedStat(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func rpmColor(_ rpm: Int?) -> Color {
        guard let rpm else { return .secondary }
        if rpm >= 1000 { return .green }
        if rpm >= 300 { return .orange }
        return .red
    }

    // MARK: - Network Details

    private var networkDetailsSection: some View {
        let s = state.snapshot
        return VStack(spacing: 5) {
            HStack(spacing: 12) {
                detailItem(label: "Local IP", value: s.localIPv4 ?? "—")
                detailItem(label: "Router", value: s.gatewayIPv4 ?? "—")
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("Interface")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(s.interfaceName)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                .fixedSize()

                HStack(spacing: 6) {
                    Text("BSSID")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(s.bssid ?? (s.isConnected ? "Hidden" : "—"))
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity)
            }

            if s.isConnected, let currentBSSID = s.bssid {
                HStack(spacing: 6) {
                    Text("Mesh Node")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let matched = state.matchedMeshNode {
                        HStack(spacing: 5) {
                            Text(matched.node.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if matched.kind == .derived {
                                Text("from \(matched.node.macAddress)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            Button {
                                uiState.resetMeshEditor()
                                uiState.page = .meshNodes(returnToSettings: false)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Configure mesh nodes")
                        }
                    } else {
                        Button("Name this node…") {
                            uiState.resetMeshEditor()
                            uiState.draftNodeMAC = currentBSSID
                            uiState.page = .meshNodes(returnToSettings: false)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func detailItem(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 10) {
            Button {
                state.copyDiagnosticsToClipboard()
                uiState.copiedFeedback = true
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    uiState.copiedFeedback = false
                }
            } label: {
                Label(uiState.copiedFeedback ? "Copied" : "Copy Diagnostics", systemImage: uiState.copiedFeedback ? "checkmark" : "doc.on.doc")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(uiState.copiedFeedback ? .green : .secondary)

            Spacer()

            Button {
                state.refreshNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Refresh now")

            Button {
                uiState.draftPingHost = state.pingHost
                uiState.pingHostError = nil
                uiState.page = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Settings")

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    // MARK: - Helpers

    private func qualityColor(_ quality: SignalQuality) -> Color {
        switch quality {
        case .excellent: return .green
        case .good: return .mint
        case .fair: return .orange
        case .weak: return .red
        case .offline: return .secondary
        }
    }

    private func hopHealthColor(_ health: HopHealth) -> Color {
        switch health {
        case .healthy: return .green
        case .degraded: return .orange
        case .critical: return .red
        case .unknown: return .secondary.opacity(0.5)
        }
    }
}
