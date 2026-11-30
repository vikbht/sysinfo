import Foundation
import Testing
@testable import SysInfoWiFiCore

@Suite("SysInfoWiFiCore Tests")
struct SysInfoWiFiCoreTests {
    @Test("SignalQuality evaluates RSSI and SNR across ranges")
    func signalQualityEvaluation() {
        let strong = SignalQuality.evaluate(rssi: -48, snr: 40)
        #expect(strong.quality == .excellent)
        #expect(strong.score >= 85)

        let fair = SignalQuality.evaluate(rssi: -68, snr: 22)
        #expect(fair.quality == .fair || fair.quality == .good)
        #expect(fair.score >= 40 && fair.score <= 65)

        let weak = SignalQuality.evaluate(rssi: -86, snr: 8)
        #expect(weak.quality == .weak)
        #expect(weak.score < 35)

        let offline = SignalQuality.evaluate(rssi: nil, snr: nil)
        #expect(offline.quality == .offline)
        #expect(offline.score == 0)
    }

    @Test("ThroughputMonitor computes byte deltas and guards counter resets")
    func throughputComputation() {
        let prev = InterfaceByteCounts(rxBytes: 1_000_000, txBytes: 500_000)
        let curr = InterfaceByteCounts(rxBytes: 3_000_000, txBytes: 1_000_000)
        let rate = ThroughputMonitor.computeRate(previous: prev, current: curr, elapsedSeconds: 2.0)

        #expect(rate.downloadBytesPerSec == 1_000_000)
        #expect(rate.uploadBytesPerSec == 250_000)

        let reset = InterfaceByteCounts(rxBytes: 100, txBytes: 50)
        let wrapped = ThroughputMonitor.computeRate(previous: curr, current: reset, elapsedSeconds: 2.0)
        #expect(wrapped.downloadBytesPerSec == 0)
        #expect(wrapped.uploadBytesPerSec == 0)

        let tiny = ThroughputMonitor.computeRate(previous: prev, current: curr, elapsedSeconds: 0.01)
        #expect(tiny == .zero)
    }

    @Test("PingMonitor parses macOS ping output and strictly validates hosts")
    func pingParsingAndValidation() {
        let sampleOutput = """
        PING 1.1.1.1 (1.1.1.1): 56 data bytes
        64 bytes from 1.1.1.1: icmp_seq=0 ttl=57 time=11.482 ms

        --- 1.1.1.1 ping statistics ---
        1 packets transmitted, 1 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 11.482/11.482/11.482/0.000 ms
        """
        #expect(PingMonitor.parseLatencyMs(from: sampleOutput) == 11.482)

        let summaryOnly = "round-trip min/avg/max/stddev = 2.100/2.450/2.800/0.350 ms"
        #expect(PingMonitor.parseLatencyMs(from: summaryOnly) == 2.450)

        let timeoutOutput = """
        PING 192.0.2.1 (192.0.2.1): 56 data bytes
        Request timeout for icmp_seq 0
        """
        #expect(PingMonitor.parseLatencyMs(from: timeoutOutput) == nil)

        // Valid IPv4 and RFC-1123 hostnames
        #expect(PingMonitor.isValidHost("1.1.1.1"))
        #expect(PingMonitor.isValidHost("192.168.1.1"))
        #expect(PingMonitor.isValidHost("dns.google"))
        #expect(PingMonitor.isValidHost("one.one.one.one"))
        #expect(PingMonitor.isValidHost("my-router.local"))

        // Rejected: flags, whitespace, IPv6 colons, malformed dots/hyphens, shell metachars
        #expect(!PingMonitor.isValidHost("-c 5 1.1.1.1"))
        #expect(!PingMonitor.isValidHost("-f"))
        #expect(!PingMonitor.isValidHost(" 1.1.1.1"))
        #expect(!PingMonitor.isValidHost("1.1.1.1 "))
        #expect(!PingMonitor.isValidHost("1.1.1.1; rm -rf /"))
        #expect(!PingMonitor.isValidHost("::1"))
        #expect(!PingMonitor.isValidHost("a..b.com"))
        #expect(!PingMonitor.isValidHost(".example.com"))
        #expect(!PingMonitor.isValidHost("example.com."))
        #expect(!PingMonitor.isValidHost("bad-.example.com"))
        #expect(!PingMonitor.isValidHost("1.2.3.999"))
        #expect(!PingMonitor.isValidHost("12345"))
        #expect(!PingMonitor.isValidHost(""))
    }

    @Test("NetworkInfoProvider validates strict IPv4 strings")
    func ipv4Validation() {
        #expect(NetworkInfoProvider.isValidIPv4("192.168.1.1"))
        #expect(NetworkInfoProvider.isValidIPv4("10.0.0.1"))
        #expect(!NetworkInfoProvider.isValidIPv4("256.1.1.1"))
        #expect(!NetworkInfoProvider.isValidIPv4("192.168.1.1;id"))
        #expect(!NetworkInfoProvider.isValidIPv4("::1"))
        #expect(!NetworkInfoProvider.isValidIPv4("router.local"))
    }

    @Test("TextSanitizer strips control/bidi characters and redacts BSSID")
    func textSanitizationAndRedaction() {
        let rogueSSID = "Corp\u{202E}WiFi\nStatus: Fake\r\u{0007}"
        let cleaned = TextSanitizer.sanitizeNetworkIdentifier(rogueSSID)
        #expect(cleaned == "CorpWiFiStatus: Fake")
        #expect(cleaned?.contains("\n") == false)
        #expect(cleaned?.contains("\u{202E}") == false)

        #expect(TextSanitizer.redactBSSID("a4:2b:8c:19:f0:11") == "a4:2b:8c:xx:xx:11")
        #expect(TextSanitizer.redactBSSID("invalid") == "<Redacted>")
        #expect(TextSanitizer.redactBSSID(nil) == nil)
    }

    @Test("Menu bar text formats every display mode and redacts diagnostics by default")
    func menuBarFormatting() {
        let snapshot = WiFiSnapshot(
            interfaceName: "en0",
            isPowerOn: true,
            isConnected: true,
            ssid: "Home-5G",
            bssid: "a4:2b:8c:19:f0:11",
            rssi: -52,
            noise: -90,
            transmitRateMbps: 866.4,
            channelNumber: 149,
            channelBand: "5 GHz",
            channelWidth: "80 MHz",
            phyMode: "Wi-Fi 6",
            security: "WPA3 Personal",
            countryCode: "US",
            localIPv4: "192.168.1.42",
            gatewayIPv4: "192.168.1.1",
            throughput: ThroughputSample(downloadBytesPerSec: 12_500_000, uploadBytesPerSec: 450_000),
            latency: LatencySnapshot(
                gatewayHost: "192.168.1.1",
                gatewayMs: 2.3,
                internetHost: "1.1.1.1",
                internetMs: 14.2,
                lastUpdated: Date()
            )
        )

        #expect(snapshot.snr == 38)
        #expect(snapshot.menuBarText(for: .rssi) == "-52 dBm")
        #expect(snapshot.menuBarText(for: .txRate) == "866 Mbps")
        #expect(snapshot.menuBarText(for: .snr) == "SNR 38 dB")
        #expect(snapshot.menuBarText(for: .throughput) == "↓12.5M ↑450K")
        #expect(snapshot.menuBarText(for: .latency) == "14 ms")
        #expect(snapshot.menuBarText(for: .iconOnly) == nil)

        let redactedReport = snapshot.diagnosticsReport()
        #expect(redactedReport.contains("Home-5G"))
        #expect(redactedReport.contains("a4:2b:8c:xx:xx:11"))
        #expect(!redactedReport.contains("a4:2b:8c:19:f0:11"))
        #expect(redactedReport.contains("-52 dBm"))
        #expect(redactedReport.contains("2.3 ms"))
        #expect(redactedReport.contains("14 ms"))

        let unredactedReport = snapshot.diagnosticsReport(redactSensitive: false)
        #expect(unredactedReport.contains("a4:2b:8c:19:f0:11"))

        let speed = SpeedTestResult(downloadMbps: 342.4, uploadMbps: 118.2, downloadRPM: 1240, uploadRPM: 1105)
        let withSpeed = snapshot.diagnosticsReport(speedTest: speed)
        #expect(withSpeed.contains("342 Mbps"))
        #expect(withSpeed.contains("118 Mbps"))
        #expect(withSpeed.contains("1105 RPM (High)"))
    }

    @Test("SpeedTestMonitor parses macOS networkQuality JSON payloads and rejects malformed input")
    func speedTestParsing() throws {
        // Modern macOS payload with separate dl_responsiveness / ul_responsiveness
        let modernJSON = Data("""
        {
          "dl_throughput": 425500000,
          "ul_throughput": 94200000,
          "dl_responsiveness": 1180.4,
          "ul_responsiveness": 920.2,
          "base_rtt": 9.8,
          "interface_name": "en0"
        }
        """.utf8)

        let modern = try SpeedTestMonitor.parseOutput(modernJSON)
        #expect(abs(modern.downloadMbps - 425.5) < 0.01)
        #expect(abs(modern.uploadMbps - 94.2) < 0.01)
        #expect(modern.downloadRPM == 1180)
        #expect(modern.uploadRPM == 920)
        #expect(modern.overallRPM == 920)
        #expect(modern.responsivenessRating == "Medium")
        #expect(modern.interfaceName == "en0")

        // Legacy macOS payload with single responsiveness field
        let legacyJSON = Data("""
        {
          "dl_throughput": 85200000,
          "ul_throughput": 22100000,
          "responsiveness": 1450
        }
        """.utf8)

        let legacy = try SpeedTestMonitor.parseOutput(legacyJSON)
        #expect(SpeedTestResult.formatMbps(legacy.downloadMbps) == "85.2 Mbps")
        #expect(legacy.overallRPM == 1450)
        #expect(legacy.responsivenessRating == "High")

        // Low RPM rating & invalid JSON rejection
        let low = SpeedTestResult(downloadMbps: 12, uploadMbps: 4, overallRPM: 180)
        #expect(low.responsivenessRating == "Low")

        #expect(throws: SpeedTestError.invalidOutput) {
            try SpeedTestMonitor.parseOutput(Data("not json".utf8))
        }
        #expect(throws: SpeedTestError.invalidOutput) {
            try SpeedTestMonitor.parseOutput(Data("{}".utf8))
        }
    }
}
