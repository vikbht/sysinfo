import Foundation

public enum TextSanitizer {
    private static let bidiControlScalars: Set<UInt32> = [
        0x061C, // ARABIC LETTER MARK
        0x200E, // LEFT-TO-RIGHT MARK
        0x200F, // RIGHT-TO-LEFT MARK
        0x202A, // LRE
        0x202B, // RLE
        0x202C, // PDF
        0x202D, // LRO
        0x202E, // RLO
        0x2066, // LRI
        0x2067, // RLI
        0x2068, // FSI
        0x2069  // PDI
    ]

    /// Strips control characters, newlines, and Unicode bidirectional override characters from untrusted network strings.
    public static func sanitizeNetworkIdentifier(_ raw: String?, maxLength: Int = 64) -> String? {
        guard let raw else { return nil }
        let filteredScalars = raw.unicodeScalars.filter { scalar in
            if scalar.value < 0x20 || scalar.value == 0x7F { return false }
            if bidiControlScalars.contains(scalar.value) { return false }
            if CharacterSet.controlCharacters.contains(scalar) { return false }
            return true
        }
        let cleaned = String(String.UnicodeScalarView(filteredScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(maxLength))
    }

    /// Masks middle octets of a MAC/BSSID (e.g. "a4:2b:8c:19:f0:11" -> "a4:2b:8c:xx:xx:11") to reduce geolocation exposure.
    public static func redactBSSID(_ bssid: String?) -> String? {
        guard let cleaned = sanitizeNetworkIdentifier(bssid, maxLength: 32) else { return nil }
        let octets = cleaned.split(separator: ":")
        guard octets.count == 6 else { return "<Redacted>" }
        return "\(octets[0]):\(octets[1]):\(octets[2]):xx:xx:\(octets[5])"
    }
}

public enum SignalQuality: String, Sendable, Equatable {
    case excellent
    case good
    case fair
    case weak
    case offline

    public var label: String {
        switch self {
        case .excellent: return "Excellent"
        case .good: return "Good"
        case .fair: return "Fair"
        case .weak: return "Weak"
        case .offline: return "Offline"
        }
    }

    public var signalTag: String {
        switch self {
        case .excellent: return "Strong"
        case .good: return "Good"
        case .fair: return "Moderate"
        case .weak: return "Poor"
        case .offline: return "None"
        }
    }

    public var bars: Int {
        switch self {
        case .excellent: return 3
        case .good: return 3
        case .fair: return 2
        case .weak: return 1
        case .offline: return 0
        }
    }

    /// Evaluates Wi-Fi RF quality from RSSI (dBm) and SNR (dB).
    public static func evaluate(rssi: Int?, snr: Int?) -> (score: Int, quality: SignalQuality) {
        guard let rssi else {
            return (0, .offline)
        }

        // Map RSSI from [-92, -42] dBm -> [0, 100]
        let rssiNorm = max(0.0, min(1.0, Double(rssi - (-92)) / 50.0))

        let combined: Double
        if let snr {
            // Map SNR from [5, 42] dB -> [0, 100]
            let snrNorm = max(0.0, min(1.0, Double(snr - 5) / 37.0))
            // Weight RSSI 60% and SNR 40% so high noise floor degrades quality realistically
            combined = (rssiNorm * 0.6) + (snrNorm * 0.4)
        } else {
            combined = rssiNorm
        }

        let score = Int((combined * 100.0).rounded())

        let quality: SignalQuality
        if score >= 75 {
            quality = .excellent
        } else if score >= 55 {
            quality = .good
        } else if score >= 35 {
            quality = .fair
        } else {
            quality = .weak
        }

        return (score, quality)
    }
}

public enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case rssi
    case txRate
    case snr
    case throughput
    case latency
    case iconOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rssi: return "Icon + Signal (RSSI)"
        case .txRate: return "Icon + Link Speed"
        case .snr: return "Icon + SNR"
        case .throughput: return "Live ↓/↑ Speed"
        case .latency: return "Icon + Internet Ping"
        case .iconOnly: return "Icon Only"
        }
    }
}

public struct ThroughputSample: Sendable, Equatable {
    public let downloadBytesPerSec: Double
    public let uploadBytesPerSec: Double

    public static let zero = ThroughputSample(downloadBytesPerSec: 0, uploadBytesPerSec: 0)

    public init(downloadBytesPerSec: Double, uploadBytesPerSec: Double) {
        self.downloadBytesPerSec = max(0, downloadBytesPerSec)
        self.uploadBytesPerSec = max(0, uploadBytesPerSec)
    }
}

public enum ByteRateFormatter {
    public static func formatDetailed(_ bytesPerSec: Double) -> String {
        let clamped = max(0, bytesPerSec)
        if clamped >= 1_000_000_000 {
            return String(format: "%.1f GB/s", clamped / 1_000_000_000)
        } else if clamped >= 1_000_000 {
            return String(format: "%.1f MB/s", clamped / 1_000_000)
        } else if clamped >= 1_000 {
            return String(format: "%.0f KB/s", clamped / 1_000)
        } else {
            return String(format: "%.0f B/s", clamped)
        }
    }

    public static func formatCompact(_ bytesPerSec: Double) -> String {
        let clamped = max(0, bytesPerSec)
        if clamped >= 1_000_000_000 {
            return String(format: "%.1fG", clamped / 1_000_000_000)
        } else if clamped >= 1_000_000 {
            return String(format: "%.1fM", clamped / 1_000_000)
        } else if clamped >= 1_000 {
            return String(format: "%.0fK", clamped / 1_000)
        } else {
            return "0K"
        }
    }
}

public enum HopHealth: String, Sendable, Equatable {
    case unknown
    case healthy
    case degraded
    case critical
}

public enum HealthSeverity: String, Sendable, Equatable {
    case healthy
    case warning
    case critical
}

public enum HealthCategory: String, Sendable, Equatable {
    case healthy
    case localWiFiLag
    case upstreamSlowdown
    case routerUnreachable
    case internetUnreachable
}

public struct PingHopStats: Sendable, Equatable {
    public let latestMs: Double?
    public let averageMs: Double?
    public let baselineMs: Double?
    public let jitterMs: Double?
    public let packetLossPercent: Double
    public let consecutiveTimeouts: Int
    public let sampleCount: Int
    public let health: HopHealth

    public static let empty = PingHopStats(
        latestMs: nil,
        averageMs: nil,
        baselineMs: nil,
        jitterMs: nil,
        packetLossPercent: 0,
        consecutiveTimeouts: 0,
        sampleCount: 0,
        health: .unknown
    )

    public init(
        latestMs: Double?,
        averageMs: Double?,
        baselineMs: Double?,
        jitterMs: Double?,
        packetLossPercent: Double,
        consecutiveTimeouts: Int,
        sampleCount: Int,
        health: HopHealth
    ) {
        self.latestMs = latestMs
        self.averageMs = averageMs
        self.baselineMs = baselineMs
        self.jitterMs = jitterMs
        self.packetLossPercent = max(0, min(100, packetLossPercent))
        self.consecutiveTimeouts = max(0, consecutiveTimeouts)
        self.sampleCount = max(0, sampleCount)
        self.health = health
    }

    public static func formatJitter(_ jitterMs: Double?) -> String? {
        guard let jitterMs else { return nil }
        if jitterMs < 10 {
            return String(format: "±%.1f ms", jitterMs)
        }
        return String(format: "±%.0f ms", jitterMs.rounded())
    }
}

public struct ConnectionHealthIssue: Sendable, Equatable {
    public let severity: HealthSeverity
    public let category: HealthCategory
    public let title: String
    public let detail: String

    public static let healthy = ConnectionHealthIssue(
        severity: .healthy,
        category: .healthy,
        title: "Healthy",
        detail: ""
    )

    public init(severity: HealthSeverity, category: HealthCategory, title: String, detail: String) {
        self.severity = severity
        self.category = category
        self.title = title
        self.detail = detail
    }
}

public struct LatencySnapshot: Sendable, Equatable {
    public let gatewayHost: String?
    public let gatewayMs: Double?
    public let internetHost: String
    public let internetMs: Double?
    public let gatewayStats: PingHopStats
    public let internetStats: PingHopStats
    public let health: ConnectionHealthIssue
    public let lastUpdated: Date?

    public static func empty(internetHost: String = "1.1.1.1") -> LatencySnapshot {
        LatencySnapshot(
            gatewayHost: nil,
            gatewayMs: nil,
            internetHost: internetHost,
            internetMs: nil,
            gatewayStats: .empty,
            internetStats: .empty,
            health: .healthy,
            lastUpdated: nil
        )
    }

    public init(
        gatewayHost: String?,
        gatewayMs: Double?,
        internetHost: String,
        internetMs: Double?,
        gatewayStats: PingHopStats = .empty,
        internetStats: PingHopStats = .empty,
        health: ConnectionHealthIssue = .healthy,
        lastUpdated: Date?
    ) {
        self.gatewayHost = gatewayHost
        self.gatewayMs = gatewayMs
        self.internetHost = internetHost
        self.internetMs = internetMs
        self.gatewayStats = gatewayStats
        self.internetStats = internetStats
        self.health = health
        self.lastUpdated = lastUpdated
    }

    public static func formatMs(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        if ms < 10 {
            return String(format: "%.1f ms", ms)
        }
        return String(format: "%.0f ms", ms.rounded())
    }
}

public enum AlertSensitivity: String, CaseIterable, Identifiable, Sendable {
    case relaxed
    case balanced
    case strict

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .relaxed: return "Relaxed"
        case .balanced: return "Balanced"
        case .strict: return "Strict"
        }
    }

    public struct HopThresholds: Sendable, Equatable {
        public let warnRttMs: Double
        public let critRttMs: Double
        public let warnJitterMs: Double
        public let critJitterMs: Double
        public let baselineMultiplier: Double
        public let baselineMinDeltaMs: Double
        public let warnLossPct: Double
        public let critLossPct: Double
        public let critConsecutiveTimeouts: Int
    }

    public var gatewayThresholds: HopThresholds {
        switch self {
        case .relaxed:
            return HopThresholds(
                warnRttMs: 60, critRttMs: 150,
                warnJitterMs: 35, critJitterMs: 80,
                baselineMultiplier: 4.0, baselineMinDeltaMs: 40,
                warnLossPct: 15, critLossPct: 35, critConsecutiveTimeouts: 4
            )
        case .balanced:
            return HopThresholds(
                warnRttMs: 35, critRttMs: 100,
                warnJitterMs: 20, critJitterMs: 50,
                baselineMultiplier: 3.0, baselineMinDeltaMs: 25,
                warnLossPct: 10, critLossPct: 25, critConsecutiveTimeouts: 3
            )
        case .strict:
            return HopThresholds(
                warnRttMs: 18, critRttMs: 55,
                warnJitterMs: 10, critJitterMs: 28,
                baselineMultiplier: 2.5, baselineMinDeltaMs: 15,
                warnLossPct: 5, critLossPct: 20, critConsecutiveTimeouts: 2
            )
        }
    }

    public var internetThresholds: HopThresholds {
        switch self {
        case .relaxed:
            return HopThresholds(
                warnRttMs: 140, critRttMs: 260,
                warnJitterMs: 50, critJitterMs: 110,
                baselineMultiplier: 3.0, baselineMinDeltaMs: 70,
                warnLossPct: 15, critLossPct: 35, critConsecutiveTimeouts: 4
            )
        case .balanced:
            return HopThresholds(
                warnRttMs: 90, critRttMs: 180,
                warnJitterMs: 30, critJitterMs: 75,
                baselineMultiplier: 2.5, baselineMinDeltaMs: 45,
                warnLossPct: 10, critLossPct: 25, critConsecutiveTimeouts: 3
            )
        case .strict:
            return HopThresholds(
                warnRttMs: 60, critRttMs: 130,
                warnJitterMs: 18, critJitterMs: 45,
                baselineMultiplier: 2.0, baselineMinDeltaMs: 30,
                warnLossPct: 5, critLossPct: 20, critConsecutiveTimeouts: 2
            )
        }
    }
}

/// Maintains bounded rolling windows for Gateway and Internet ping probes to compute
/// smoothed RTT, outlier-resistant jitter, packet loss %, and root-cause connection health.
public struct PingHistoryTracker: Sendable {
    public let maxSamples: Int
    private var gatewaySamples: [Double?] = []
    private var internetSamples: [Double?] = []
    private var lastGatewayHost: String?
    private var lastInternetHost: String = "1.1.1.1"
    private var lastTimestamp: Date?

    public init(maxSamples: Int = 30) {
        self.maxSamples = max(5, maxSamples)
    }

    public mutating func reset() {
        gatewaySamples.removeAll()
        internetSamples.removeAll()
        lastGatewayHost = nil
        lastTimestamp = nil
    }

    public mutating func record(
        gatewayHost: String?,
        gatewayMs: Double?,
        internetHost: String,
        internetMs: Double?,
        sensitivity: AlertSensitivity = .balanced,
        timestamp: Date = Date()
    ) -> LatencySnapshot {
        lastGatewayHost = gatewayHost
        lastInternetHost = internetHost
        lastTimestamp = timestamp

        if let gatewayHost, !gatewayHost.isEmpty {
            gatewaySamples.append(gatewayMs)
            if gatewaySamples.count > maxSamples {
                gatewaySamples.removeFirst(gatewaySamples.count - maxSamples)
            }
        } else {
            gatewaySamples.removeAll()
        }

        internetSamples.append(internetMs)
        if internetSamples.count > maxSamples {
            internetSamples.removeFirst(internetSamples.count - maxSamples)
        }

        return currentSnapshot(sensitivity: sensitivity)
    }

    /// Re-evaluates the existing rolling window using a new sensitivity preset without losing history.
    public func currentSnapshot(sensitivity: AlertSensitivity) -> LatencySnapshot {
        guard !internetSamples.isEmpty || !gatewaySamples.isEmpty else {
            return .empty(internetHost: lastInternetHost)
        }

        let gwThresholds = sensitivity.gatewayThresholds
        let netThresholds = sensitivity.internetThresholds

        let gwStats = Self.evaluateHop(samples: gatewaySamples, thresholds: gwThresholds)
        let netStats = Self.evaluateHop(samples: internetSamples, thresholds: netThresholds)

        let issue = Self.diagnose(
            gatewayHost: lastGatewayHost,
            gateway: gwStats,
            gatewayCritTimeouts: gwThresholds.critConsecutiveTimeouts,
            internetHost: lastInternetHost,
            internet: netStats,
            internetCritTimeouts: netThresholds.critConsecutiveTimeouts
        )

        return LatencySnapshot(
            gatewayHost: lastGatewayHost,
            gatewayMs: gwStats.latestMs,
            internetHost: lastInternetHost,
            internetMs: netStats.latestMs,
            gatewayStats: gwStats,
            internetStats: netStats,
            health: issue,
            lastUpdated: lastTimestamp
        )
    }

    public static func evaluateHop(
        samples: [Double?],
        thresholds: AlertSensitivity.HopThresholds
    ) -> PingHopStats {
        guard !samples.isEmpty else { return .empty }

        let latest = samples.last ?? nil
        let successful = samples.compactMap { $0 }
        let timeouts = samples.count - successful.count
        let lossPct = (Double(timeouts) / Double(samples.count)) * 100.0

        var consecutiveTimeouts = 0
        for sample in samples.reversed() {
            if sample == nil {
                consecutiveTimeouts += 1
            } else {
                break
            }
        }

        let average: Double? = successful.isEmpty
            ? nil
            : successful.reduce(0, +) / Double(successful.count)

        // Long-window median baseline (requires >= 8 successful samples to stabilize)
        let baseline: Double? = successful.count >= 8 ? Self.median(of: successful) : nil

        // Recent smoothed RTT: median of successful probes in the last 5 samples.
        // Ignores isolated 1-2 probe Wi-Fi/AWDL/mesh scan spikes while catching sustained lag quickly.
        let recentWindow = Array(samples.suffix(5))
        let recentSuccessful = recentWindow.compactMap { $0 }
        let recentMedianMs: Double? = recentSuccessful.count >= 3 ? Self.median(of: recentSuccessful) : nil

        // Outlier-resistant recent jitter over the last 10 successful probes:
        // Drops the top 2 successive diffs (up-edge + down-edge of a single isolated spike) when >= 5 diffs exist.
        let recentForJitter = Array(successful.suffix(10))
        let jitter: Double?
        if recentForJitter.count >= 2 {
            var diffs: [Double] = []
            diffs.reserveCapacity(recentForJitter.count - 1)
            for idx in 1..<recentForJitter.count {
                diffs.append(abs(recentForJitter[idx] - recentForJitter[idx - 1]))
            }
            if diffs.count >= 5 {
                let sortedDiffs = diffs.sorted()
                let trimmed = sortedDiffs.dropLast(2)
                jitter = trimmed.reduce(0, +) / Double(trimmed.count)
            } else if diffs.count >= 3 {
                jitter = Self.median(of: diffs)
            } else {
                jitter = diffs.reduce(0, +) / Double(diffs.count)
            }
        } else {
            jitter = nil
        }

        // Relative spike only triggers on sustained recent median elevation above an established baseline
        let relativeSpike: Bool
        if let recentMedianMs, let baseline, baseline > 0 {
            relativeSpike = recentMedianMs >= baseline * thresholds.baselineMultiplier
                && (recentMedianMs - baseline) >= thresholds.baselineMinDeltaMs
        } else {
            relativeSpike = false
        }

        // Loss triggers require repeated drops rather than a single stray ICMP packet
        let hasCriticalLoss = consecutiveTimeouts >= thresholds.critConsecutiveTimeouts
            || (samples.count >= 10 && timeouts >= 3 && lossPct >= thresholds.critLossPct)
        let hasWarningLoss = consecutiveTimeouts >= 2
            || (samples.count >= 10 && timeouts >= 2 && lossPct >= thresholds.warnLossPct)

        let hasEnoughJitterSamples = recentForJitter.count >= 4

        let health: HopHealth
        if hasCriticalLoss
            || (recentMedianMs ?? 0) >= thresholds.critRttMs
            || (hasEnoughJitterSamples && (jitter ?? 0) >= thresholds.critJitterMs)
        {
            health = .critical
        } else if hasWarningLoss
            || (recentMedianMs ?? 0) >= thresholds.warnRttMs
            || (hasEnoughJitterSamples && (jitter ?? 0) >= thresholds.warnJitterMs)
            || relativeSpike
        {
            health = .degraded
        } else if !successful.isEmpty {
            health = .healthy
        } else {
            health = .unknown
        }

        return PingHopStats(
            latestMs: latest,
            averageMs: average,
            baselineMs: baseline,
            jitterMs: jitter,
            packetLossPercent: lossPct,
            consecutiveTimeouts: consecutiveTimeouts,
            sampleCount: samples.count,
            health: health
        )
    }

    private static func median(of values: [Double]) -> Double {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }

    public static func diagnose(
        gatewayHost: String?,
        gateway: PingHopStats,
        gatewayCritTimeouts: Int = 3,
        internetHost: String,
        internet: PingHopStats,
        internetCritTimeouts: Int = 3
    ) -> ConnectionHealthIssue {
        // 1. Router itself is unreachable (sustained consecutive gateway timeouts)
        if gateway.sampleCount > 0 && gateway.consecutiveTimeouts >= gatewayCritTimeouts {
            let target = gatewayHost ?? "router"
            return ConnectionHealthIssue(
                severity: .critical,
                category: .routerUnreachable,
                title: "Router Unreachable",
                detail: "Wi-Fi is connected, but \(target) isn't responding (\(Int(gateway.packetLossPercent.rounded()))% loss)"
            )
        }

        // 2. Router is reachable, but internet is completely timing out
        if internet.sampleCount > 0 && internet.consecutiveTimeouts >= internetCritTimeouts && gateway.health != .critical {
            let gwText = LatencySnapshot.formatMs(gateway.latestMs)
            return ConnectionHealthIssue(
                severity: .critical,
                category: .internetUnreachable,
                title: "No Internet Access",
                detail: "Router OK (\(gwText)), but \(internetHost) timed out"
            )
        }

        // 3. Gateway is degraded or critical -> local Wi-Fi / router bottleneck
        if gateway.health == .critical || gateway.health == .degraded {
            let severity: HealthSeverity = (gateway.health == .critical || internet.health == .critical) ? .critical : .warning
            var parts: [String] = []
            if let gwMs = gateway.latestMs {
                parts.append("Gateway \(LatencySnapshot.formatMs(gwMs))")
            } else {
                parts.append("Gateway timeout")
            }
            if let jitter = gateway.jitterMs, jitter >= 10, let jStr = PingHopStats.formatJitter(jitter) {
                parts.append("\(jStr) jitter")
            }
            if gateway.packetLossPercent >= 5 {
                parts.append("\(Int(gateway.packetLossPercent.rounded()))% loss")
            }
            return ConnectionHealthIssue(
                severity: severity,
                category: .localWiFiLag,
                title: severity == .critical ? "Local Wi-Fi / Router Issue" : "Wi-Fi / Router Lag",
                detail: parts.joined(separator: " · ")
            )
        }

        // 4. Gateway is healthy, but Internet is degraded or critical -> upstream / ISP / VPN bottleneck
        if internet.health == .critical || internet.health == .degraded {
            let severity: HealthSeverity = (internet.health == .critical) ? .critical : .warning
            var parts: [String] = []
            if let gwMs = gateway.latestMs {
                parts.append("Router OK (\(LatencySnapshot.formatMs(gwMs)))")
            }
            if let netMs = internet.latestMs {
                parts.append("Internet \(LatencySnapshot.formatMs(netMs))")
            } else {
                parts.append("Internet timeout")
            }
            if internet.packetLossPercent >= 5 {
                parts.append("\(Int(internet.packetLossPercent.rounded()))% loss")
            } else if let jitter = internet.jitterMs, jitter >= 20, let jStr = PingHopStats.formatJitter(jitter) {
                parts.append("\(jStr) jitter")
            }
            return ConnectionHealthIssue(
                severity: severity,
                category: .upstreamSlowdown,
                title: severity == .critical ? "Upstream / ISP Degradation" : "Upstream / ISP Slowdown",
                detail: parts.joined(separator: " · ")
            )
        }

        return .healthy
    }
}

public struct SignalHistoryPoint: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let rssi: Int
    public let noise: Int

    public init(id: UUID = UUID(), timestamp: Date = Date(), rssi: Int, noise: Int) {
        self.id = id
        self.timestamp = timestamp
        self.rssi = rssi
        self.noise = noise
    }
}

public struct SpeedTestResult: Sendable, Equatable {
    public let downloadMbps: Double
    public let uploadMbps: Double
    public let downloadRPM: Int?
    public let uploadRPM: Int?
    public let overallRPM: Int?
    public let baseRttMs: Double?
    public let interfaceName: String?
    public let completedAt: Date

    public init(
        downloadMbps: Double,
        uploadMbps: Double,
        downloadRPM: Int? = nil,
        uploadRPM: Int? = nil,
        overallRPM: Int? = nil,
        baseRttMs: Double? = nil,
        interfaceName: String? = nil,
        completedAt: Date = Date()
    ) {
        self.downloadMbps = max(0, downloadMbps)
        self.uploadMbps = max(0, uploadMbps)
        self.downloadRPM = downloadRPM
        self.uploadRPM = uploadRPM
        if let overallRPM {
            self.overallRPM = overallRPM
        } else if let dl = downloadRPM, let ul = uploadRPM {
            self.overallRPM = min(dl, ul)
        } else {
            self.overallRPM = downloadRPM ?? uploadRPM
        }
        self.baseRttMs = baseRttMs
        self.interfaceName = interfaceName
        self.completedAt = completedAt
    }

    /// Apple's RPM (Round-trips Per Minute) responsiveness rating scale.
    public var responsivenessRating: String {
        guard let rpm = overallRPM else { return "—" }
        if rpm >= 1000 { return "High" }
        if rpm >= 300 { return "Medium" }
        return "Low"
    }

    public static func formatMbps(_ mbps: Double) -> String {
        if mbps >= 100 {
            return String(format: "%.0f Mbps", mbps.rounded())
        }
        return String(format: "%.1f Mbps", mbps)
    }
}

public enum SpeedTestState: Sendable, Equatable {
    case idle
    case running(startedAt: Date)
    case completed(SpeedTestResult)
    case failed(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var result: SpeedTestResult? {
        if case let .completed(res) = self { return res }
        return nil
    }
}

public struct WiFiSnapshot: Sendable, Equatable {
    public let interfaceName: String
    public let isPowerOn: Bool
    public let isConnected: Bool
    public let ssid: String?
    public let bssid: String?
    public let rssi: Int?
    public let noise: Int?
    public let snr: Int?
    public let qualityScore: Int
    public let quality: SignalQuality
    public let transmitRateMbps: Double?
    public let channelNumber: Int?
    public let channelBand: String?
    public let channelWidth: String?
    public let phyMode: String?
    public let security: String?
    public let countryCode: String?
    public let localIPv4: String?
    public let gatewayIPv4: String?
    public let throughput: ThroughputSample
    public let latency: LatencySnapshot
    public let timestamp: Date

    public init(
        interfaceName: String,
        isPowerOn: Bool,
        isConnected: Bool,
        ssid: String?,
        bssid: String?,
        rssi: Int?,
        noise: Int?,
        transmitRateMbps: Double?,
        channelNumber: Int?,
        channelBand: String?,
        channelWidth: String?,
        phyMode: String?,
        security: String?,
        countryCode: String?,
        localIPv4: String?,
        gatewayIPv4: String?,
        throughput: ThroughputSample,
        latency: LatencySnapshot,
        timestamp: Date = Date()
    ) {
        self.interfaceName = interfaceName
        self.isPowerOn = isPowerOn
        self.isConnected = isConnected
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        if let rssi, let noise {
            self.snr = rssi - noise
        } else {
            self.snr = nil
        }
        let evaluated = SignalQuality.evaluate(rssi: isConnected ? rssi : nil, snr: isConnected ? self.snr : nil)
        self.qualityScore = evaluated.score
        self.quality = evaluated.quality
        self.transmitRateMbps = transmitRateMbps
        self.channelNumber = channelNumber
        self.channelBand = channelBand
        self.channelWidth = channelWidth
        self.phyMode = phyMode
        self.security = security
        self.countryCode = countryCode
        self.localIPv4 = localIPv4
        self.gatewayIPv4 = gatewayIPv4
        self.throughput = throughput
        self.latency = latency
        self.timestamp = timestamp
    }

    public static func disconnected(
        interfaceName: String = "en0",
        isPowerOn: Bool = true,
        internetHost: String = "1.1.1.1"
    ) -> WiFiSnapshot {
        WiFiSnapshot(
            interfaceName: interfaceName,
            isPowerOn: isPowerOn,
            isConnected: false,
            ssid: nil,
            bssid: nil,
            rssi: nil,
            noise: nil,
            transmitRateMbps: nil,
            channelNumber: nil,
            channelBand: nil,
            channelWidth: nil,
            phyMode: nil,
            security: nil,
            countryCode: nil,
            localIPv4: nil,
            gatewayIPv4: nil,
            throughput: .zero,
            latency: .empty(internetHost: internetHost)
        )
    }

    public var channelSummary: String {
        guard isConnected else {
            return isPowerOn ? "Wi-Fi on · Not connected" : "Wi-Fi powered off"
        }
        var parts: [String] = []
        if let band = channelBand { parts.append(band) }
        if let ch = channelNumber {
            if let width = channelWidth {
                parts.append("Ch \(ch) (\(width))")
            } else {
                parts.append("Ch \(ch)")
            }
        }
        if let sec = security, sec != "Unknown" {
            parts.append(sec)
        }
        return parts.isEmpty ? "Connected (\(interfaceName))" : parts.joined(separator: " · ")
    }

    public func menuBarText(for mode: MenuBarDisplayMode) -> String? {
        if mode == .iconOnly { return nil }
        guard isConnected else {
            return isPowerOn ? "Off" : "Wi-Fi Off"
        }

        switch mode {
        case .iconOnly:
            return nil
        case .rssi:
            guard let rssi else { return "—" }
            return "\(rssi) dBm"
        case .txRate:
            guard let tx = transmitRateMbps, tx > 0 else { return "—" }
            return "\(Int(tx.rounded())) Mbps"
        case .snr:
            guard let snr else { return "—" }
            return "SNR \(snr) dB"
        case .throughput:
            let down = ByteRateFormatter.formatCompact(throughput.downloadBytesPerSec)
            let up = ByteRateFormatter.formatCompact(throughput.uploadBytesPerSec)
            return "↓\(down) ↑\(up)"
        case .latency:
            return LatencySnapshot.formatMs(latency.internetMs)
        }
    }

    public func diagnosticsReport(
        redactSensitive: Bool = true,
        speedTest: SpeedTestResult? = nil,
        meshNode: MeshNodeMatch? = nil
    ) -> String {
        let formatter = ISO8601DateFormatter()
        let safeSSID = TextSanitizer.sanitizeNetworkIdentifier(ssid) ?? "<Redacted / Unavailable>"
        let safeBSSID: String
        if redactSensitive {
            safeBSSID = TextSanitizer.redactBSSID(bssid) ?? "<Redacted / Unavailable>"
        } else {
            safeBSSID = TextSanitizer.sanitizeNetworkIdentifier(bssid, maxLength: 32) ?? "<Redacted / Unavailable>"
        }

        let gwMeta = Self.formatHopDiagnostics(latency.gatewayStats, host: gatewayIPv4 ?? "—")
        let netMeta = Self.formatHopDiagnostics(latency.internetStats, host: latency.internetHost)

        var lines: [String] = [
            "SysInfo Wi-Fi Diagnostics (\(formatter.string(from: timestamp)))",
            "----------------------------------------",
            "Status:       \(isConnected ? "Connected (\(quality.label), \(qualityScore)%)" : (isPowerOn ? "Disconnected" : "Wi-Fi Off"))",
            "Link Health:  \(latency.health.severity == .healthy ? "Healthy" : "\(latency.health.title) — \(latency.health.detail)")",
            "Interface:    \(interfaceName)",
            "SSID:         \(safeSSID)",
            "BSSID:        \(safeBSSID)"
        ]

        if let meshNode {
            let matchNote = meshNode.kind == .exact ? "exact" : "derived"
            lines.append("Mesh Node:    \(meshNode.node.name) (\(matchNote))")
        }

        lines.append(contentsOf: [
            "PHY / Band:   \(phyMode ?? "—") · \(channelSummary)",
            "Signal RSSI:  \(rssi.map { "\($0) dBm" } ?? "—")",
            "Noise Floor:  \(noise.map { "\($0) dBm" } ?? "—")",
            "SNR:          \(snr.map { "\($0) dB" } ?? "—")",
            "Link Speed:   \(transmitRateMbps.map { "\(Int($0.rounded())) Mbps" } ?? "—")",
            "Throughput:   ↓ \(ByteRateFormatter.formatDetailed(throughput.downloadBytesPerSec)) / ↑ \(ByteRateFormatter.formatDetailed(throughput.uploadBytesPerSec))",
            "Gateway Ping: \(LatencySnapshot.formatMs(latency.gatewayMs)) (\(gwMeta))",
            "Internet Ping:\(LatencySnapshot.formatMs(latency.internetMs)) (\(netMeta))",
            "Local IP:     \(localIPv4 ?? "—")",
            "Router IP:    \(gatewayIPv4 ?? "—")"
        ])

        if let speedTest {
            let rpmStr = speedTest.overallRPM.map { "\($0) RPM (\(speedTest.responsivenessRating))" } ?? "—"
            lines.append("Speed Test:   ↓ \(SpeedTestResult.formatMbps(speedTest.downloadMbps)) / ↑ \(SpeedTestResult.formatMbps(speedTest.uploadMbps)) · \(rpmStr)")
        }

        return lines.joined(separator: "\n")
    }

    private static func formatHopDiagnostics(_ stats: PingHopStats, host: String) -> String {
        var parts = [host]
        if let avg = stats.averageMs {
            parts.append("avg \(LatencySnapshot.formatMs(avg))")
        }
        if let jitter = PingHopStats.formatJitter(stats.jitterMs) {
            parts.append("jitter \(jitter)")
        }
        if stats.sampleCount > 0 && stats.packetLossPercent > 0 {
            parts.append("\(Int(stats.packetLossPercent.rounded()))% loss")
        }
        return parts.joined(separator: ", ")
    }
}
