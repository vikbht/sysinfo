import Darwin
import Foundation

public struct InterfaceByteCounts: Sendable, Equatable {
    public let rxBytes: UInt64
    public let txBytes: UInt64

    public init(rxBytes: UInt64, txBytes: UInt64) {
        self.rxBytes = rxBytes
        self.txBytes = txBytes
    }
}

public final class ThroughputMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var lastInterface: String?
    private var lastCounts: InterfaceByteCounts?
    private var lastTimestamp: TimeInterval?

    public init() {}

    public func sample(interfaceName: String) -> ThroughputSample {
        guard let counts = Self.readByteCounts(interfaceName: interfaceName) else {
            return .zero
        }
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        defer { lock.unlock() }

        defer {
            lastInterface = interfaceName
            lastCounts = counts
            lastTimestamp = now
        }

        guard lastInterface == interfaceName,
              let previousCounts = lastCounts,
              let previousTime = lastTimestamp
        else {
            return .zero
        }

        let elapsed = now - previousTime
        return Self.computeRate(previous: previousCounts, current: counts, elapsedSeconds: elapsed)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        lastInterface = nil
        lastCounts = nil
        lastTimestamp = nil
    }

    public static func computeRate(
        previous: InterfaceByteCounts,
        current: InterfaceByteCounts,
        elapsedSeconds: Double
    ) -> ThroughputSample {
        guard elapsedSeconds > 0.05 else { return .zero }

        let rxDelta = current.rxBytes >= previous.rxBytes ? (current.rxBytes - previous.rxBytes) : 0
        let txDelta = current.txBytes >= previous.txBytes ? (current.txBytes - previous.txBytes) : 0

        return ThroughputSample(
            downloadBytesPerSec: Double(rxDelta) / elapsedSeconds,
            uploadBytesPerSec: Double(txDelta) / elapsedSeconds
        )
    }

    private static func readByteCounts(interfaceName: String) -> InterfaceByteCounts? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return nil
        }
        defer { freeifaddrs(ifaddrPtr) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            let entry = current.pointee
            if let namePtr = entry.ifa_name,
               String(cString: namePtr) == interfaceName,
               let addr = entry.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let dataPtr = entry.ifa_data
            {
                let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                return InterfaceByteCounts(
                    rxBytes: UInt64(ifData.ifi_ibytes),
                    txBytes: UInt64(ifData.ifi_obytes)
                )
            }
            cursor = entry.ifa_next
        }

        return nil
    }
}
