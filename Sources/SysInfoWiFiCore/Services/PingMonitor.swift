import Darwin
import Foundation

public final class PingMonitor: Sendable {
    private static let maxOutputBytes = 8_192

    public init() {}

    /// Measures gateway and internet ICMP RTT concurrently without blocking the caller.
    public func measure(gatewayHost: String?, internetHost: String) async -> LatencySnapshot {
        let trimmedInternet = internetHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetInternet = trimmedInternet.isEmpty ? "1.1.1.1" : trimmedInternet

        async let gatewayRtt: Double? = {
            guard let gatewayHost, NetworkInfoProvider.isValidIPv4(gatewayHost) else { return nil }
            return await self.pingOnce(host: gatewayHost, timeoutMs: 1200)
        }()

        async let internetRtt: Double? = self.pingOnce(host: targetInternet, timeoutMs: 1500)

        let (gwMs, netMs) = await (gatewayRtt, internetRtt)
        return LatencySnapshot(
            gatewayHost: gatewayHost,
            gatewayMs: gwMs,
            internetHost: targetInternet,
            internetMs: netMs,
            lastUpdated: Date()
        )
    }

    public func pingOnce(host: String, timeoutMs: Int = 1500) async -> Double? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidHost(trimmed) else { return nil }

        let clampedTimeoutMs = max(250, min(5000, timeoutMs))
        let hardDeadlineSeconds = Double(clampedTimeoutMs) / 1000.0 + 1.5

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.environment = [:]
        process.arguments = ["-c", "1", "-n", "-W", "\(clampedTimeoutMs)", "-t", "2", "--", trimmed]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        let coordinator = ProcessCoordinator(process: process)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Watchdog timer guards against stalled DNS resolution (getaddrinfo)
                let watchdog = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                watchdog.schedule(deadline: .now() + hardDeadlineSeconds)
                watchdog.setEventHandler {
                    coordinator.cancelOrTerminate()
                }

                process.terminationHandler = { proc in
                    watchdog.cancel()
                    let data = (try? outputPipe.fileHandleForReading.read(upToCount: Self.maxOutputBytes)) ?? Data()
                    try? outputPipe.fileHandleForReading.close()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    let ms = (proc.terminationStatus == 0) ? Self.parseLatencyMs(from: text) : nil
                    if coordinator.claimResume() {
                        continuation.resume(returning: ms)
                    }
                }

                if Task.isCancelled || !coordinator.markLaunching() {
                    watchdog.cancel()
                    try? outputPipe.fileHandleForReading.close()
                    try? outputPipe.fileHandleForWriting.close()
                    if coordinator.claimResume() {
                        continuation.resume(returning: nil)
                    }
                    return
                }

                do {
                    try process.run()
                    // Close parent's write end so EOF is observed cleanly when child exits
                    try? outputPipe.fileHandleForWriting.close()
                    coordinator.markLaunched()
                    watchdog.resume()
                } catch {
                    watchdog.cancel()
                    try? outputPipe.fileHandleForReading.close()
                    try? outputPipe.fileHandleForWriting.close()
                    if coordinator.claimResume() {
                        continuation.resume(returning: nil)
                    }
                }
            }
        } onCancel: {
            coordinator.cancelOrTerminate()
        }
    }

    /// Validates that `host` is a strict IPv4 address or RFC-1123 hostname (no leading/trailing whitespace, flags, colons, or shell characters).
    public static func isValidHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253 else { return false }
        // Reject leading/trailing whitespace so callers must pass a clean host
        guard host.trimmingCharacters(in: .whitespacesAndNewlines) == host else { return false }

        if NetworkInfoProvider.isValidIPv4(host) {
            return true
        }

        // Strict RFC-1123 hostname validation (labels 1..63 chars, alphanumeric + interior hyphens)
        guard !host.hasPrefix("."), !host.hasSuffix("."), !host.hasPrefix("-") else {
            return false
        }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !labels.isEmpty else { return false }

        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return false }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
            let validChars = label.unicodeScalars.allSatisfy { scalar in
                (scalar.value >= 0x30 && scalar.value <= 0x39) || // 0-9
                (scalar.value >= 0x41 && scalar.value <= 0x5A) || // A-Z
                (scalar.value >= 0x61 && scalar.value <= 0x7A) || // a-z
                scalar.value == 0x2D                               // -
            }
            guard validChars else { return false }
        }

        // Reject all-numeric last label (invalid TLD / ambiguous octal/integer IP)
        if let lastLabel = labels.last, lastLabel.allSatisfy(\.isNumber) {
            return false
        }

        return true
    }

    /// Parses RTT in milliseconds from macOS `/sbin/ping` output.
    public static func parseLatencyMs(from output: String) -> Double? {
        if let timeRange = output.range(of: "time=") {
            let tail = output[timeRange.upperBound...]
            let token = tail.prefix { $0.isNumber || $0 == "." }
            if let value = Double(token) {
                return value
            }
        }

        if let summaryRange = output.range(of: "stddev = ") {
            let tail = output[summaryRange.upperBound...]
            let parts = tail.split(separator: "/")
            if parts.count >= 2, let avg = Double(parts[1]) {
                return avg
            }
        }

        return nil
    }
}

private final class ProcessCoordinator: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var cancelled = false
    private var launched = false
    private var resumed = false

    init(process: Process) {
        self.process = process
    }

    func markLaunching() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !cancelled
    }

    func markLaunched() {
        lock.lock()
        launched = true
        let shouldTerminate = cancelled
        lock.unlock()
        if shouldTerminate, process.isRunning {
            process.terminate()
        }
    }

    func cancelOrTerminate() {
        lock.lock()
        cancelled = true
        let shouldTerminate = launched
        lock.unlock()
        if shouldTerminate, process.isRunning {
            process.terminate()
        }
    }

    func claimResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if resumed { return false }
        resumed = true
        return true
    }
}
