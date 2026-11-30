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

    @Test("PingMonitor parses macOS ping output and validates hosts")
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

        #expect(PingMonitor.isValidHost("1.1.1.1"))
        #expect(PingMonitor.isValidHost("192.168.1.1"))
        #expect(PingMonitor.isValidHost("dns.google"))
        #expect(!PingMonitor.isValidHost("-c 5 1.1.1.1"))
        #expect(!PingMonitor.isValidHost("1.1.1.1; rm -rf /"))
        #expect(!PingMonitor.isValidHost(""))
    }

    @Test("Menu bar text formats every display mode")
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

        let report = snapshot.diagnosticsReport()
        #expect(report.contains("Home-5G"))
        #expect(report.contains("-52 dBm"))
        #expect(report.contains("2.3 ms"))
        #expect(report.contains("14 ms"))
    }
}
