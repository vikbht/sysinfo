import Foundation

public final class PingMonitor: Sendable {
    public init() {}

    /// Measures gateway and internet ICMP RTT concurrently without blocking the caller.
    public func measure(gatewayHost: String?, internetHost: String) async -> LatencySnapshot {
        let trimmedInternet = internetHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetInternet = trimmedInternet.isEmpty ? "1.1.1.1" : trimmedInternet

        async let gatewayRtt: Double? = {
            guard let gatewayHost, !gatewayHost.isEmpty else { return nil }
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
        guard Self.isValidHost(host) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/sbin/ping")
        process.arguments = ["-c", "1", "-n", "-W", "\(timeoutMs)", "-t", "2", host]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let gate = ContinuationGate()

                process.terminationHandler = { proc in
                    let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    try? outputPipe.fileHandleForReading.close()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    let ms = (proc.terminationStatus == 0) ? Self.parseLatencyMs(from: text) : nil
                    if gate.claim() {
                        continuation.resume(returning: ms)
                    }
                }

                do {
                    try process.run()
                } catch {
                    try? outputPipe.fileHandleForReading.close()
                    if gate.claim() {
                        continuation.resume(returning: nil)
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    /// Validates host strings before passing to `/sbin/ping` (disallows whitespace or leading flags).
    public static func isValidHost(_ host: String) -> Bool {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-"), trimmed.count <= 253 else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Parses RTT in milliseconds from macOS `/sbin/ping` output.
    public static func parseLatencyMs(from output: String) -> Double? {
        // Match per-packet line: "... time=12.345 ms"
        if let timeRange = output.range(of: "time=") {
            let tail = output[timeRange.upperBound...]
            let token = tail.prefix { $0.isNumber || $0 == "." }
            if let value = Double(token) {
                return value
            }
        }

        // Fallback: summary line "round-trip min/avg/max/stddev = 1.234/1.234/1.234/0.000 ms"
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

private final class ContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}
