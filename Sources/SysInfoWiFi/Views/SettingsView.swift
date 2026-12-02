import SwiftUI
import SysInfoWiFiCore

struct SettingsView: View {
    @Bindable var state: AppState
    @Bindable var uiState: PopoverUIState
    let onOpenMeshNodes: () -> Void
    let onDone: () -> Void

    private let pingPresets = ["1.1.1.1", "8.8.8.8", "9.9.9.9"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("Settings")
                    .font(.headline)
                Spacer()
                Button("Done") {
                    commitPingHostIfChanged()
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                // Menu Bar Style
                VStack(alignment: .leading, spacing: 5) {
                    Text("Menu Bar Display")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Menu Bar Display", selection: $state.menuBarMode) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                // Refresh Interval
                VStack(alignment: .leading, spacing: 5) {
                    Text("Refresh Interval")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Picker("Refresh Interval", selection: $state.pollInterval) {
                        Text("1s").tag(1.0)
                        Text("2s").tag(2.0)
                        Text("5s").tag(5.0)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                // Latency Monitoring
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Gateway & Internet Ping", isOn: $state.pingEnabled)
                        .font(.callout)

                    if state.pingEnabled {
                        HStack(spacing: 6) {
                            Text("Host")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("1.1.1.1", text: $uiState.draftPingHost)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.caption, design: .monospaced))
                                .onSubmit {
                                    commitPingHost()
                                }
                            Button("Apply") {
                                commitPingHost()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        if let error = uiState.pingHostError {
                            Text(error)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }

                        HStack(spacing: 6) {
                            ForEach(pingPresets, id: \.self) { preset in
                                Button(preset) {
                                    uiState.draftPingHost = preset
                                    uiState.pingHostError = nil
                                    state.pingHost = preset
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Alert Sensitivity")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Picker("Alert Sensitivity", selection: $state.alertSensitivity) {
                                ForEach(AlertSensitivity.allCases) { level in
                                    Text(level.title).tag(level)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                        }
                        .padding(.top, 2)
                    }
                }

                Divider()

                // Mesh Nodes Mapping
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mesh Nodes")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(state.meshNodes.isEmpty
                             ? "Map node MAC IDs to friendly names"
                             : "\(state.meshNodes.count) \(state.meshNodes.count == 1 ? "node" : "nodes") configured")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Configure…", action: onOpenMeshNodes)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                Divider()

                // Location Permission for SSID / BSSID
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("SSID / BSSID Access")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(locationBadgeText)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(state.locationState.isAuthorized ? .green : .orange)
                    }

                    if !state.locationState.isAuthorized {
                        Text("macOS requires Location Services to read Wi-Fi SSID and BSSID.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("Request Permission") {
                                state.requestLocationPermission()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Open System Settings") {
                                state.openLocationSettings()
                            }
                            .buttonStyle(.link)
                            .controlSize(.small)
                        }
                    }
                }

                Divider()

                // Launch at Login
                VStack(alignment: .leading, spacing: 3) {
                    Toggle("Launch at Login", isOn: $state.launchAtLogin)
                        .font(.callout)
                        .disabled(!state.isRunningFromAppBundle)
                    if !state.isRunningFromAppBundle {
                        Text("Run the built SysInfoWiFi.app bundle to enable Launch at Login.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(14)
        }
    }

    private func commitPingHost() {
        let trimmed = uiState.draftPingHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PingMonitor.isValidHost(trimmed) else {
            uiState.pingHostError = "Enter a valid IPv4 address or hostname (e.g. 1.1.1.1)."
            return
        }
        uiState.pingHostError = nil
        uiState.draftPingHost = trimmed
        state.pingHost = trimmed
    }

    private func commitPingHostIfChanged() {
        let trimmed = uiState.draftPingHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != state.pingHost && PingMonitor.isValidHost(trimmed) {
            state.pingHost = trimmed
        }
        uiState.pingHostError = nil
    }

    private var locationBadgeText: String {
        switch state.locationState {
        case .authorized: return "Granted"
        case .notDetermined: return "Not Requested"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        }
    }
}
