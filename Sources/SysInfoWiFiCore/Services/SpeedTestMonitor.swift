import Foundation

public enum SpeedTestError: Error, LocalizedError, Sendable, Equatable {
    case executableMissing
    case cancelled
    case processFailed(Int32)
    case invalidOutput

    public var errorDescription: String? {
        switch self {
        case .executableMissing:
            return "macOS networkQuality tool not found."
        case .cancelled:
            return "Speed test cancelled."
        case .processFailed(let code):
            return "Speed test failed (exit \(code))."
        case .invalidOutput:
            return "Could not parse speed test results."
        }
    }
}

public final class SpeedTestMonitor: Sendable {
    private static let executablePath = "/usr/bin/networkQuality"
    private static let maxOutputBytes = 65_536

    public init() {}

    /// Runs macOS's built-in `/usr/bin/networkQuality -c` asynchronously with clean cancellation and bounded runtime.
    public func runTest(maxRuntimeSeconds: Int = 15) async throws -> SpeedTestResult {
        guard FileManager.default.isExecutableFile(atPath: Self.executablePath) else {
            throw SpeedTestError.executableMissing
        }

        let clampedRuntime = max(5, min(30, maxRuntimeSeconds))
        let hardDeadlineSeconds = Double(clampedRuntime) + 10.0

        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.executablePath)
        process.environment = [:]
        process.arguments = ["-c", "-M", "\(clampedRuntime)"]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        let coordinator = SpeedTestCoordinator(process: process)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let watchdog = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                watchdog.schedule(deadline: .now() + hardDeadlineSeconds)
                watchdog.setEventHandler {
                    coordinator.cancelOrTerminate()
                }

                process.terminationHandler = { proc in
                    watchdog.cancel()
                    let data = (try? outputPipe.fileHandleForReading.read(upToCount: Self.maxOutputBytes)) ?? Data()
                    try? outputPipe.fileHandleForReading.close()

                    guard coordinator.claimResume() else { return }

                    if coordinator.wasCancelled {
                        continuation.resume(throwing: SpeedTestError.cancelled)
                        return
                    }

                    guard proc.terminationStatus == 0 else {
                        continuation.resume(throwing: SpeedTestError.processFailed(proc.terminationStatus))
                        return
                    }

                    do {
                        let parsed = try Self.parseOutput(data)
                        continuation.resume(returning: parsed)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }

                if Task.isCancelled || !coordinator.markLaunching() {
                    watchdog.cancel()
                    try? outputPipe.fileHandleForReading.close()
                    try? outputPipe.fileHandleForWriting.close()
                    if coordinator.claimResume() {
                        continuation.resume(throwing: SpeedTestError.cancelled)
                    }
                    return
                }

                do {
                    try process.run()
                    try? outputPipe.fileHandleForWriting.close()
                    coordinator.markLaunched()
                    watchdog.resume()
                } catch {
                    watchdog.cancel()
                    try? outputPipe.fileHandleForReading.close()
                    try? outputPipe.fileHandleForWriting.close()
                    if coordinator.claimResume() {
                        continuation.resume(throwing: SpeedTestError.executableMissing)
                    }
                }
            }
        } onCancel: {
            coordinator.cancelOrTerminate()
        }
    }

    /// Parses JSON output from `/usr/bin/networkQuality -c`.
    public static func parseOutput(_ data: Data) throws -> SpeedTestResult {
        guard !data.isEmpty else {
            throw SpeedTestError.invalidOutput
        }

        let payload: NetworkQualityPayload
        do {
            payload = try JSONDecoder().decode(NetworkQualityPayload.self, from: data)
        } catch {
            throw SpeedTestError.invalidOutput
        }

        guard let dlBps = payload.dlThroughput, let ulBps = payload.ulThroughput else {
            throw SpeedTestError.invalidOutput
        }

        let dlRPM = payload.dlResponsiveness.map { Int($0.rounded()) }
        let ulRPM = payload.ulResponsiveness.map { Int($0.rounded()) }
        let legacyRPM = payload.responsiveness.map { Int($0.rounded()) }

        return SpeedTestResult(
            downloadMbps: dlBps / 1_000_000.0,
            uploadMbps: ulBps / 1_000_000.0,
            downloadRPM: dlRPM,
            uploadRPM: ulRPM,
            overallRPM: legacyRPM,
            baseRttMs: payload.baseRtt,
            interfaceName: payload.interfaceName,
            completedAt: Date()
        )
    }
}

private struct NetworkQualityPayload: Decodable {
    let dlThroughput: Double?
    let ulThroughput: Double?
    let dlResponsiveness: Double?
    let ulResponsiveness: Double?
    let responsiveness: Double?
    let baseRtt: Double?
    let interfaceName: String?

    enum CodingKeys: String, CodingKey {
        case dlThroughput = "dl_throughput"
        case ulThroughput = "ul_throughput"
        case dlResponsiveness = "dl_responsiveness"
        case ulResponsiveness = "ul_responsiveness"
        case responsiveness = "responsiveness"
        case baseRtt = "base_rtt"
        case interfaceName = "interface_name"
    }
}

private final class SpeedTestCoordinator: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var cancelled = false
    private var launched = false
    private var resumed = false

    init(process: Process) {
        self.process = process
    }

    var wasCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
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
