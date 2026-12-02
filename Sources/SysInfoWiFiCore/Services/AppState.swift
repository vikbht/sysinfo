import AppKit
import Foundation
import Network
import Observation
import ServiceManagement

@MainActor
@Observable
public final class AppState {
    public private(set) var snapshot: WiFiSnapshot
    public private(set) var history: [SignalHistoryPoint] = []
    public private(set) var locationState: LocationAuthorizationState
    public private(set) var isSleeping = false
    public private(set) var isPinging = false
    public private(set) var speedTestState: SpeedTestState = .idle
    public private(set) var meshNodes: [MeshNode] = []
    public private(set) var lastDiagnosticsCopiedAt: Date?

    public var matchDerivedMeshBSSIDs: Bool {
        didSet {
            defaults.set(matchDerivedMeshBSSIDs, forKey: Keys.matchDerivedMeshBSSIDs)
        }
    }

    public var matchedMeshNode: MeshNodeMatch? {
        guard snapshot.isConnected else { return nil }
        return MeshNodeMatcher.match(
            bssid: snapshot.bssid,
            against: meshNodes,
            matchDerivedBSSIDs: matchDerivedMeshBSSIDs
        )
    }

    public var menuBarMode: MenuBarDisplayMode {
        didSet {
            defaults.set(menuBarMode.rawValue, forKey: Keys.menuBarMode)
        }
    }

    public var pollInterval: TimeInterval {
        didSet {
            defaults.set(pollInterval, forKey: Keys.pollInterval)
            restartPollingLoop()
        }
    }

    public var pingEnabled: Bool {
        didSet {
            defaults.set(pingEnabled, forKey: Keys.pingEnabled)
            if !pingEnabled {
                pingTask?.cancel()
                pingTask = nil
                isPinging = false
                pingHistory.reset()
                latestLatency = .empty(internetHost: pingHost)
                refreshRFAndNetwork()
            } else {
                triggerPingIfNeeded(force: true)
            }
        }
    }

    public var pingHost: String {
        didSet {
            let sanitized = pingHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolved = PingMonitor.isValidHost(sanitized) ? sanitized : "1.1.1.1"
            defaults.set(resolved, forKey: Keys.pingHost)
            if sanitized != oldValue {
                pingHistory.reset()
                latestLatency = .empty(internetHost: resolved)
            }
            if pingEnabled && PingMonitor.isValidHost(sanitized) {
                triggerPingIfNeeded(force: true)
            }
        }
    }

    public var alertSensitivity: AlertSensitivity {
        didSet {
            defaults.set(alertSensitivity.rawValue, forKey: Keys.alertSensitivity)
            if pingEnabled && snapshot.isConnected {
                let reevaluated = pingHistory.currentSnapshot(sensitivity: alertSensitivity)
                self.latestLatency = reevaluated
                let s = self.snapshot
                self.snapshot = WiFiSnapshot(
                    interfaceName: s.interfaceName,
                    isPowerOn: s.isPowerOn,
                    isConnected: s.isConnected,
                    ssid: s.ssid,
                    bssid: s.bssid,
                    rssi: s.rssi,
                    noise: s.noise,
                    transmitRateMbps: s.transmitRateMbps,
                    channelNumber: s.channelNumber,
                    channelBand: s.channelBand,
                    channelWidth: s.channelWidth,
                    phyMode: s.phyMode,
                    security: s.security,
                    countryCode: s.countryCode,
                    localIPv4: s.localIPv4,
                    gatewayIPv4: s.gatewayIPv4,
                    throughput: s.throughput,
                    latency: reevaluated,
                    timestamp: s.timestamp
                )
            }
        }
    }

    public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            updateLaunchAtLogin(enabled: launchAtLogin)
        }
    }

    public var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    private let wifiMonitor = WiFiMonitor()
    private let throughputMonitor = ThroughputMonitor()
    private let networkInfoProvider = NetworkInfoProvider()
    private let pingMonitor = PingMonitor()
    private let speedTestMonitor = SpeedTestMonitor()
    private let locationManager = LocationAuthManager()
    private let defaults: UserDefaults

    private let maxHistoryPoints = 60
    private var pingHistory = PingHistoryTracker(maxSamples: 30)
    private var lastGatewayHost: String?
    private var latestLatency: LatencySnapshot
    private var lastPingTimestamp: Date = .distantPast
    private var pollingTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var speedTestTask: Task<Void, Never>?
    private var pathDebounceTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    private enum Keys {
        static let menuBarMode = "sysinfo.wifi.menuBarMode"
        static let pollInterval = "sysinfo.wifi.pollInterval"
        static let pingEnabled = "sysinfo.wifi.pingEnabled"
        static let pingHost = "sysinfo.wifi.pingHost"
        static let alertSensitivity = "sysinfo.wifi.alertSensitivity"
        static let meshNodes = "sysinfo.wifi.meshNodes"
        static let matchDerivedMeshBSSIDs = "sysinfo.wifi.matchDerivedMeshBSSIDs"
    }

    public init(defaults: UserDefaults = .standard, startMonitoring: Bool = true) {
        self.defaults = defaults

        let savedMode = defaults.string(forKey: Keys.menuBarMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .rssi
        let savedInterval = defaults.double(forKey: Keys.pollInterval)
        let interval = [1.0, 2.0, 5.0].contains(savedInterval) ? savedInterval : 2.0
        let savedPingEnabled = defaults.object(forKey: Keys.pingEnabled) as? Bool ?? true
        let rawSavedPingHost = (defaults.string(forKey: Keys.pingHost) ?? "1.1.1.1")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedPingHost = PingMonitor.isValidHost(rawSavedPingHost) ? rawSavedPingHost : "1.1.1.1"
        let savedSensitivity = defaults.string(forKey: Keys.alertSensitivity)
            .flatMap(AlertSensitivity.init(rawValue:)) ?? .balanced
        let savedDerivedMatch = defaults.object(forKey: Keys.matchDerivedMeshBSSIDs) as? Bool ?? true
        let savedMeshNodes: [MeshNode] = {
            guard let data = defaults.data(forKey: Keys.meshNodes),
                  let decoded = try? JSONDecoder().decode([MeshNode].self, from: data)
            else {
                return []
            }
            return decoded.compactMap { node in
                guard let cleanName = TextSanitizer.sanitizeNetworkIdentifier(node.name, maxLength: 40),
                      let cleanMAC = MeshNodeMatcher.normalizeMAC(node.macAddress)
                else {
                    return nil
                }
                return MeshNode(id: node.id, name: cleanName, macAddress: cleanMAC)
            }
        }()

        self.menuBarMode = savedMode
        self.pollInterval = interval
        self.pingEnabled = savedPingEnabled
        self.pingHost = savedPingHost
        self.alertSensitivity = savedSensitivity
        self.matchDerivedMeshBSSIDs = savedDerivedMatch
        self.meshNodes = savedMeshNodes
        self.latestLatency = .empty(internetHost: savedPingHost)
        self.snapshot = .disconnected(internetHost: savedPingHost)
        self.locationState = locationManager.state
        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        locationManager.onStatusChange = { [weak self] newState in
            guard let self else { return }
            self.locationState = newState
            self.refreshRFAndNetwork()
        }

        if startMonitoring {
            start()
        }
    }

    public func start() {
        setupSleepObservers()
        setupPathMonitor()
        refreshNow()
        restartPollingLoop()
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        pingTask?.cancel()
        pingTask = nil
        speedTestTask?.cancel()
        speedTestTask = nil
        pathDebounceTask?.cancel()
        pathDebounceTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        sleepObserver = nil
        wakeObserver = nil
    }

    public func refreshNow() {
        refreshRFAndNetwork()
        triggerPingIfNeeded(force: true)
    }

    public func requestLocationPermission() {
        locationManager.requestPermission()
    }

    public func openLocationSettings() {
        locationManager.openLocationSettings()
    }

    public func copyDiagnosticsToClipboard() {
        let report = snapshot.diagnosticsReport(
            redactSensitive: true,
            speedTest: speedTestState.result,
            meshNode: matchedMeshNode
        )
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(report, forType: .string)
        // Signal clipboard history managers not to retain network identifiers
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        lastDiagnosticsCopiedAt = Date()
    }

    // MARK: - Mesh Node Management

    @discardableResult
    public func addMeshNode(name: String, macAddress: String) -> String? {
        guard let cleanName = TextSanitizer.sanitizeNetworkIdentifier(name, maxLength: 40) else {
            return "Enter a node name (e.g. Living Room)."
        }
        guard let cleanMAC = MeshNodeMatcher.normalizeMAC(macAddress) else {
            return "Enter a valid MAC address (e.g. fc:91:5e:12:ba:c0)."
        }
        if meshNodes.contains(where: { $0.macAddress == cleanMAC }) {
            return "A node with MAC \(cleanMAC) already exists."
        }
        meshNodes.append(MeshNode(name: cleanName, macAddress: cleanMAC))
        persistMeshNodes()
        return nil
    }

    @discardableResult
    public func updateMeshNode(id: UUID, name: String, macAddress: String) -> String? {
        guard let index = meshNodes.firstIndex(where: { $0.id == id }) else {
            return "Node not found."
        }
        guard let cleanName = TextSanitizer.sanitizeNetworkIdentifier(name, maxLength: 40) else {
            return "Enter a node name."
        }
        guard let cleanMAC = MeshNodeMatcher.normalizeMAC(macAddress) else {
            return "Enter a valid MAC address (e.g. fc:91:5e:12:ba:c0)."
        }
        if meshNodes.contains(where: { $0.id != id && $0.macAddress == cleanMAC }) {
            return "Another node already uses MAC \(cleanMAC)."
        }
        meshNodes[index] = MeshNode(id: id, name: cleanName, macAddress: cleanMAC)
        persistMeshNodes()
        return nil
    }

    public func removeMeshNode(id: UUID) {
        meshNodes.removeAll { $0.id == id }
        persistMeshNodes()
    }

    public func setPreviewMeshNodes(_ nodes: [MeshNode]) {
        self.meshNodes = nodes
    }

    private func persistMeshNodes() {
        if let encoded = try? JSONEncoder().encode(meshNodes) {
            defaults.set(encoded, forKey: Keys.meshNodes)
        }
    }

    public func startSpeedTest() {
        guard snapshot.isConnected, !speedTestState.isRunning else { return }
        speedTestState = .running(startedAt: Date())
        speedTestTask?.cancel()
        speedTestTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.speedTestMonitor.runTest(maxRuntimeSeconds: 15)
                guard !Task.isCancelled else { return }
                self.speedTestState = .completed(result)
            } catch SpeedTestError.cancelled {
                if self.speedTestState.isRunning {
                    self.speedTestState = .idle
                }
            } catch {
                self.speedTestState = .failed(error.localizedDescription)
            }
            self.speedTestTask = nil
        }
    }

    public func cancelSpeedTest() {
        speedTestTask?.cancel()
        speedTestTask = nil
        if speedTestState.isRunning {
            speedTestState = .idle
        }
    }

    /// Populates deterministic preview telemetry for SwiftUI previews and documentation screenshots.
    public func applyPreviewData(
        snapshot: WiFiSnapshot,
        history: [SignalHistoryPoint],
        speedTestState: SpeedTestState,
        locationState: LocationAuthorizationState = .authorized
    ) {
        self.snapshot = snapshot
        self.history = history
        self.speedTestState = speedTestState
        self.locationState = locationState
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        let interval = pollInterval
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                if !self.isSleeping {
                    self.refreshRFAndNetwork()
                    self.triggerPingIfNeeded(force: false)
                }
            }
        }
    }

    private func refreshRFAndNetwork() {
        let raw = wifiMonitor.readCurrent()
        let throughput = raw.isConnected ? throughputMonitor.sample(interfaceName: raw.interfaceName) : .zero
        let addresses = raw.isConnected ? networkInfoProvider.readAddresses(interfaceName: raw.interfaceName) : NetworkAddresses(localIPv4: nil, gatewayIPv4: nil)

        if !raw.isConnected {
            throughputMonitor.reset()
            pingHistory.reset()
            lastGatewayHost = nil
            latestLatency = .empty(internetHost: effectivePingHost)
        } else if addresses.gatewayIPv4 != lastGatewayHost {
            // Reset rolling ping baseline/loss when switching to a different router/network
            lastGatewayHost = addresses.gatewayIPv4
            pingHistory.reset()
            latestLatency = .empty(internetHost: effectivePingHost)
        }

        let newSnapshot = WiFiSnapshot(
            interfaceName: raw.interfaceName,
            isPowerOn: raw.isPowerOn,
            isConnected: raw.isConnected,
            ssid: raw.ssid,
            bssid: raw.bssid,
            rssi: raw.rssi,
            noise: raw.noise,
            transmitRateMbps: raw.transmitRateMbps,
            channelNumber: raw.channelNumber,
            channelBand: raw.channelBand,
            channelWidth: raw.channelWidth,
            phyMode: raw.phyMode,
            security: raw.security,
            countryCode: raw.countryCode,
            localIPv4: addresses.localIPv4,
            gatewayIPv4: addresses.gatewayIPv4,
            throughput: throughput,
            latency: latestLatency
        )

        self.snapshot = newSnapshot

        if raw.isConnected, let rssi = raw.rssi, let noise = raw.noise {
            history.append(SignalHistoryPoint(rssi: rssi, noise: noise))
            if history.count > maxHistoryPoints {
                history.removeFirst(history.count - maxHistoryPoints)
            }
        } else if !raw.isConnected {
            history.removeAll()
        }
    }

    private var effectivePingHost: String {
        let trimmed = pingHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "1.1.1.1" : trimmed
    }

    private func triggerPingIfNeeded(force: Bool) {
        guard pingEnabled, snapshot.isConnected, !isSleeping else {
            return
        }

        // Throttle pings to at most once every 2 seconds unless explicitly forced
        let minPingGap = max(2.0, pollInterval)
        if !force, Date().timeIntervalSince(lastPingTimestamp) < minPingGap {
            return
        }

        // Do not overlap in-flight pings
        if pingTask != nil {
            return
        }

        let gateway = snapshot.gatewayIPv4
        let internet = effectivePingHost
        isPinging = true
        lastPingTimestamp = Date()

        pingTask = Task { [weak self] in
            guard let self else { return }
            let rawResult = await self.pingMonitor.measure(gatewayHost: gateway, internetHost: internet)
            guard !Task.isCancelled else { return }
            let enriched = self.pingHistory.record(
                gatewayHost: rawResult.gatewayHost,
                gatewayMs: rawResult.gatewayMs,
                internetHost: rawResult.internetHost,
                internetMs: rawResult.internetMs,
                sensitivity: self.alertSensitivity,
                timestamp: rawResult.lastUpdated ?? Date()
            )
            self.latestLatency = enriched
            self.isPinging = false
            self.pingTask = nil
            // Update snapshot latency without perturbing throughput sample window
            let s = self.snapshot
            if s.isConnected {
                self.snapshot = WiFiSnapshot(
                    interfaceName: s.interfaceName,
                    isPowerOn: s.isPowerOn,
                    isConnected: s.isConnected,
                    ssid: s.ssid,
                    bssid: s.bssid,
                    rssi: s.rssi,
                    noise: s.noise,
                    transmitRateMbps: s.transmitRateMbps,
                    channelNumber: s.channelNumber,
                    channelBand: s.channelBand,
                    channelWidth: s.channelWidth,
                    phyMode: s.phyMode,
                    security: s.security,
                    countryCode: s.countryCode,
                    localIPv4: s.localIPv4,
                    gatewayIPv4: s.gatewayIPv4,
                    throughput: s.throughput,
                    latency: enriched,
                    timestamp: s.timestamp
                )
            }
        }
    }

    private func setupPathMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isSleeping else { return }
                self.pathDebounceTask?.cancel()
                self.pathDebounceTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled, let self, !self.isSleeping else { return }
                    let wasConnected = self.snapshot.isConnected
                    self.refreshRFAndNetwork()
                    self.triggerPingIfNeeded(force: !wasConnected && self.snapshot.isConnected)
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.sysinfo.wifi.pathmonitor", qos: .utility))
        self.pathMonitor = monitor
    }

    private func setupSleepObservers() {
        let center = NSWorkspace.shared.notificationCenter
        sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSleeping = true
                self.pingTask?.cancel()
                self.pingTask = nil
                self.isPinging = false
                self.cancelSpeedTest()
            }
        }

        wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSleeping = false
                self.throughputMonitor.reset()
                self.refreshNow()
            }
        }
    }

    private func updateLaunchAtLogin(enabled: Bool) {
        guard isRunningFromAppBundle else {
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Revert UI toggle to actual system status on failure
            self.launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
