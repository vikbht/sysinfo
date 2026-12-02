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

    @Test("PingHistoryTracker ignores isolated spikes/drops and detects sustained baseline spikes")
    func pingHistoryStatsAndBaseline() {
        var tracker = PingHistoryTracker(maxSamples: 30)

        // Establish a healthy baseline (~3 ms gateway, ~14 ms internet)
        var snap = LatencySnapshot.empty()
        for (gw, net) in [
            (2.8, 14.0), (3.1, 13.8), (2.9, 14.4), (3.0, 14.1),
            (3.2, 13.9), (2.9, 14.2), (3.1, 14.0), (3.0, 14.3)
        ] {
            snap = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: gw, internetHost: "1.1.1.1", internetMs: net)
        }
        #expect(snap.gatewayStats.health == .healthy)
        #expect(snap.internetStats.health == .healthy)
        #expect(snap.health.severity == .healthy)

        // 1. Single isolated AWDL/Wi-Fi scan spike (95 ms) followed by recovery must NOT trigger a false positive
        _ = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: 95.0, internetHost: "1.1.1.1", internetMs: 110.0)
        let afterBlip = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: 3.1, internetHost: "1.1.1.1", internetMs: 14.2)
        #expect(afterBlip.gatewayStats.health == .healthy)
        #expect(afterBlip.health.severity == .healthy)
        #expect((afterBlip.gatewayStats.jitterMs ?? 99) < 2.0)

        // 2. Single stray dropped ICMP packet must NOT trigger an alert
        let singleDrop = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: nil, internetHost: "1.1.1.1", internetMs: 14.5)
        #expect(singleDrop.gatewayStats.health == .healthy)
        #expect(singleDrop.health.severity == .healthy)

        // 3. Sustained gateway spike (3 probes at ~32 ms -> >= 3x baseline and >= +25 ms delta) triggers localWiFiLag
        _ = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: 31.0, internetHost: "1.1.1.1", internetMs: 44.0)
        _ = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: 33.0, internetHost: "1.1.1.1", internetMs: 46.0)
        let sustained = tracker.record(gatewayHost: "192.168.1.1", gatewayMs: 32.0, internetHost: "1.1.1.1", internetMs: 45.0)
        #expect(sustained.gatewayStats.health == .degraded)
        #expect(sustained.health.category == .localWiFiLag)
        #expect(sustained.health.severity == .warning)

        // Relaxed preset treats ~32 ms as healthy, while Strict/Balanced alert
        let relaxedEval = tracker.currentSnapshot(sensitivity: .relaxed)
        #expect(relaxedEval.health.severity == .healthy)
    }

    @Test("PingHistoryTracker isolates local Wi-Fi lag, upstream slowdown, and outages")
    func connectionHealthRootCauseDiagnosis() {
        // 1. Upstream / ISP slowdown (router OK, sustained internet critical >= 180 ms)
        var upstreamTracker = PingHistoryTracker(maxSamples: 10)
        var upstreamSnap = LatencySnapshot.empty()
        for _ in 0..<3 {
            upstreamSnap = upstreamTracker.record(gatewayHost: "192.168.1.1", gatewayMs: 2.5, internetHost: "1.1.1.1", internetMs: 195.0)
        }
        #expect(upstreamSnap.gatewayStats.health == .healthy)
        #expect(upstreamSnap.internetStats.health == .critical)
        #expect(upstreamSnap.health.category == .upstreamSlowdown)
        #expect(upstreamSnap.health.severity == .critical)

        // 2. No Internet Access (router OK, 3 consecutive internet timeouts)
        var wanDownTracker = PingHistoryTracker(maxSamples: 10)
        _ = wanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: 2.0, internetHost: "1.1.1.1", internetMs: nil)
        _ = wanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: 2.1, internetHost: "1.1.1.1", internetMs: nil)
        let wanDown = wanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: 2.2, internetHost: "1.1.1.1", internetMs: nil)
        #expect(wanDown.internetStats.packetLossPercent == 100)
        #expect(wanDown.internetStats.consecutiveTimeouts == 3)
        #expect(wanDown.health.category == .internetUnreachable)
        #expect(wanDown.health.severity == .critical)

        // 3. Router Unreachable (3 consecutive gateway timeouts)
        var lanDownTracker = PingHistoryTracker(maxSamples: 10)
        _ = lanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: nil, internetHost: "1.1.1.1", internetMs: nil)
        _ = lanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: nil, internetHost: "1.1.1.1", internetMs: nil)
        let lanDown = lanDownTracker.record(gatewayHost: "192.168.1.1", gatewayMs: nil, internetHost: "1.1.1.1", internetMs: nil)
        #expect(lanDown.gatewayStats.packetLossPercent == 100)
        #expect(lanDown.health.category == .routerUnreachable)
        #expect(lanDown.health.severity == .critical)

        // 4. Sustained Local Wi-Fi / Router Lag (high sustained gateway RTT & jitter)
        var wifiLagTracker = PingHistoryTracker(maxSamples: 10)
        var wifiLag = LatencySnapshot.empty()
        for (gw, net) in [(38.0, 68.0), (66.0, 96.0), (40.0, 72.0), (70.0, 102.0), (42.0, 74.0)] {
            wifiLag = wifiLagTracker.record(gatewayHost: "192.168.1.1", gatewayMs: gw, internetHost: "1.1.1.1", internetMs: net)
        }
        #expect(wifiLag.health.category == .localWiFiLag)
        #expect((wifiLag.gatewayStats.jitterMs ?? 0) >= 20.0)
    }

    @Test("MeshNodeMatcher normalizes MAC formats and resolves exact and derived radio BSSIDs")
    func meshNodeMatchingAndDerivation() {
        // Normalization across colon, hyphen, contiguous hex, and single-digit octets
        #expect(MeshNodeMatcher.normalizeMAC("FC:91:5E:12:BA:C0") == "fc:91:5e:12:ba:c0")
        #expect(MeshNodeMatcher.normalizeMAC("fc-91-5e-12-ba-c0") == "fc:91:5e:12:ba:c0")
        #expect(MeshNodeMatcher.normalizeMAC("fc915e12bac0") == "fc:91:5e:12:ba:c0")
        #expect(MeshNodeMatcher.normalizeMAC("fc:91:5:2:ba:e") == "fc:91:05:02:ba:0e")
        #expect(MeshNodeMatcher.normalizeMAC("not-a-mac") == nil)
        #expect(MeshNodeMatcher.normalizeMAC("fc:91:5e:12:ba") == nil)
        #expect(MeshNodeMatcher.normalizeMAC("zz:91:5e:12:ba:c0") == nil)

        let livingRoom = MeshNode(name: "Living Room", macAddress: "f4:f5:e8:10:20:30")
        let office = MeshNode(name: "Office", macAddress: "f4:f5:e8:40:50:fe")
        let nodes = [livingRoom, office]

        // 1. Exact match
        let exact = MeshNodeMatcher.match(bssid: "f4:f5:e8:10:20:30", against: nodes)
        #expect(exact?.node == livingRoom)
        #expect(exact?.kind == .exact)

        // 2. Derived via last-octet offset (+3)
        let offset = MeshNodeMatcher.match(bssid: "f4:f5:e8:10:20:33", against: nodes)
        #expect(offset?.node == livingRoom)
        #expect(offset?.kind == .derived)

        // 3. Derived via IEEE LAA bit flip (0xf4 -> 0xf6) + last-octet offset
        let laa = MeshNodeMatcher.match(bssid: "f6:f5:e8:10:20:34", against: nodes)
        #expect(laa?.node == livingRoom)
        #expect(laa?.kind == .derived)

        // 4. Derived via Google/Nest upper-nibble virtual BSSID (0xf4 -> 0xfc) + NIC byte rollover (:fe -> :01)
        let rollover = MeshNodeMatcher.match(bssid: "fc:f5:e8:40:51:01", against: nodes)
        #expect(rollover?.node == office)
        #expect(rollover?.kind == .derived)

        // 5. Disabled derivation rejects derived BSSID
        #expect(MeshNodeMatcher.match(bssid: "f6:f5:e8:10:20:34", against: nodes, matchDerivedBSSIDs: false) == nil)

        // 6. Unrelated node far away in NIC space does not match
        #expect(MeshNodeMatcher.match(bssid: "f4:f5:e8:99:88:77", against: nodes) == nil)
        #expect(MeshNodeMatcher.match(bssid: "aa:bb:cc:10:20:30", against: nodes) == nil)
    }

    @Test("AppState validates, persists, and matches configured mesh nodes")
    @MainActor
    func appStateMeshNodePersistence() {
        let suiteName = "com.sysinfo.wifi.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AppState(defaults: defaults, startMonitoring: false)
        #expect(state.addMeshNode(name: "", macAddress: "f4:f5:e8:10:20:30") != nil)
        #expect(state.addMeshNode(name: "Office", macAddress: "bad-mac") != nil)
        #expect(state.addMeshNode(name: "Office", macAddress: "F4-F5-E8-10-20-30") == nil)
        #expect(state.addMeshNode(name: "Duplicate", macAddress: "f4:f5:e8:10:20:30") != nil)
        #expect(state.meshNodes.count == 1)
        #expect(state.meshNodes.first?.macAddress == "f4:f5:e8:10:20:30")

        // Reload from same UserDefaults suite to verify persistence
        let reloaded = AppState(defaults: defaults, startMonitoring: false)
        #expect(reloaded.meshNodes.count == 1)
        #expect(reloaded.meshNodes.first?.name == "Office")
        #expect(reloaded.meshNodes.first?.macAddress == "f4:f5:e8:10:20:30")
    }
}
