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

public struct LatencySnapshot: Sendable, Equatable {
    public let gatewayHost: String?
    public let gatewayMs: Double?
    public let internetHost: String
    public let internetMs: Double?
    public let lastUpdated: Date?

    public static func empty(internetHost: String = "1.1.1.1") -> LatencySnapshot {
        LatencySnapshot(
            gatewayHost: nil,
            gatewayMs: nil,
            internetHost: internetHost,
            internetMs: nil,
            lastUpdated: nil
        )
    }

    public init(
        gatewayHost: String?,
        gatewayMs: Double?,
        internetHost: String,
        internetMs: Double?,
        lastUpdated: Date?
    ) {
        self.gatewayHost = gatewayHost
        self.gatewayMs = gatewayMs
        self.internetHost = internetHost
        self.internetMs = internetMs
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

    public func diagnosticsReport(redactSensitive: Bool = true, speedTest: SpeedTestResult? = nil) -> String {
        let formatter = ISO8601DateFormatter()
        let safeSSID = TextSanitizer.sanitizeNetworkIdentifier(ssid) ?? "<Redacted / Unavailable>"
        let safeBSSID: String
        if redactSensitive {
            safeBSSID = TextSanitizer.redactBSSID(bssid) ?? "<Redacted / Unavailable>"
        } else {
            safeBSSID = TextSanitizer.sanitizeNetworkIdentifier(bssid, maxLength: 32) ?? "<Redacted / Unavailable>"
        }

        var lines: [String] = [
            "SysInfo Wi-Fi Diagnostics (\(formatter.string(from: timestamp)))",
            "----------------------------------------",
            "Status:       \(isConnected ? "Connected (\(quality.label), \(qualityScore)%)" : (isPowerOn ? "Disconnected" : "Wi-Fi Off"))",
            "Interface:    \(interfaceName)",
            "SSID:         \(safeSSID)",
            "BSSID:        \(safeBSSID)",
            "PHY / Band:   \(phyMode ?? "—") · \(channelSummary)",
            "Signal RSSI:  \(rssi.map { "\($0) dBm" } ?? "—")",
            "Noise Floor:  \(noise.map { "\($0) dBm" } ?? "—")",
            "SNR:          \(snr.map { "\($0) dB" } ?? "—")",
            "Link Speed:   \(transmitRateMbps.map { "\(Int($0.rounded())) Mbps" } ?? "—")",
            "Throughput:   ↓ \(ByteRateFormatter.formatDetailed(throughput.downloadBytesPerSec)) / ↑ \(ByteRateFormatter.formatDetailed(throughput.uploadBytesPerSec))",
            "Gateway Ping: \(LatencySnapshot.formatMs(latency.gatewayMs)) (\(gatewayIPv4 ?? "—"))",
            "Internet Ping:\(LatencySnapshot.formatMs(latency.internetMs)) (\(latency.internetHost))",
            "Local IP:     \(localIPv4 ?? "—")",
            "Router IP:    \(gatewayIPv4 ?? "—")"
        ]

        if let speedTest {
            let rpmStr = speedTest.overallRPM.map { "\($0) RPM (\(speedTest.responsivenessRating))" } ?? "—"
            lines.append("Speed Test:   ↓ \(SpeedTestResult.formatMbps(speedTest.downloadMbps)) / ↑ \(SpeedTestResult.formatMbps(speedTest.uploadMbps)) · \(rpmStr)")
        }

        return lines.joined(separator: "\n")
    }
}
