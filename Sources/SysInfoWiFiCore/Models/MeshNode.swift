import Foundation

public struct MeshNode: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var macAddress: String // Normalized lowercase colon-separated (e.g. "fc:91:5e:12:ba:c0")

    public init(id: UUID = UUID(), name: String, macAddress: String) {
        self.id = id
        self.name = name
        self.macAddress = macAddress
    }
}

public enum MeshMatchKind: String, Sendable, Equatable {
    case exact
    case derived
}

public struct MeshNodeMatch: Sendable, Equatable {
    public let node: MeshNode
    public let kind: MeshMatchKind

    public init(node: MeshNode, kind: MeshMatchKind) {
        self.node = node
        self.kind = kind
    }
}

/// Normalizes MAC addresses and resolves live Wi-Fi BSSIDs to user-configured mesh nodes,
/// supporting both exact matches and vendor-standard derived radio BSSIDs (LAA bit / last-octet offset).
public enum MeshNodeMatcher {
    /// Parses a MAC address in `aa:bb:cc:dd:ee:ff`, `aa-bb-cc-dd-ee-ff`, or `aabbccddeeff` format
    /// into 6 bytes.
    public static func parseMACBytes(_ raw: String) -> [UInt8]? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Allow colon-separated, hyphen-separated, or contiguous 12-hex-digit MACs
        let hexOnly: String
        if trimmed.contains(":") || trimmed.contains("-") {
            let sep: Character = trimmed.contains(":") ? ":" : "-"
            let parts = trimmed.split(separator: sep, omittingEmptySubsequences: false)
            guard parts.count == 6 else { return nil }
            var normalizedParts: [String] = []
            for part in parts {
                guard part.count == 1 || part.count == 2 else { return nil }
                guard part.allSatisfy(\.isHexDigit) else { return nil }
                normalizedParts.append(part.count == 1 ? "0\(part)" : String(part))
            }
            hexOnly = normalizedParts.joined()
        } else {
            guard trimmed.count == 12, trimmed.allSatisfy(\.isHexDigit) else { return nil }
            hexOnly = trimmed
        }

        guard hexOnly.count == 12 else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        var idx = hexOnly.startIndex
        for _ in 0..<6 {
            let next = hexOnly.index(idx, offsetBy: 2)
            guard let byte = UInt8(hexOnly[idx..<next], radix: 16) else { return nil }
            bytes.append(byte)
            idx = next
        }
        return bytes
    }

    /// Returns a canonical lowercase `aa:bb:cc:dd:ee:ff` MAC string if valid, otherwise `nil`.
    public static func normalizeMAC(_ raw: String) -> String? {
        guard let bytes = parseMACBytes(raw) else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Resolves a connected BSSID against configured mesh nodes.
    /// Priority:
    /// 1. Exact MAC match
    /// 2. Derived radio BSSID match (when `matchDerivedBSSIDs` is true):
    ///    Matches when bytes 1..4 are identical, byte 0 shares the same upper nibble (allowing IEEE LAA/virtual-BSSID bit flips
    ///    such as `f4` <-> `f6` <-> `fc`), and byte 5 is within ±15 of the node's base MAC, selecting the closest distance.
    public static func match(
        bssid: String?,
        against nodes: [MeshNode],
        matchDerivedBSSIDs: Bool = true
    ) -> MeshNodeMatch? {
        guard let bssid, let targetBytes = parseMACBytes(bssid) else { return nil }

        // 1. Exact match always wins
        for node in nodes {
            if let nodeBytes = parseMACBytes(node.macAddress), nodeBytes == targetBytes {
                return MeshNodeMatch(node: node, kind: .exact)
            }
        }

        guard matchDerivedBSSIDs else { return nil }

        // 2. Derived radio BSSID match (pick closest distance if multiple nodes share prefix)
        var bestCandidate: (node: MeshNode, score: Int)?

        for node in nodes {
            guard let baseBytes = parseMACBytes(node.macAddress) else { continue }
            guard let score = derivedDistance(base: baseBytes, bssid: targetBytes) else { continue }
            if bestCandidate == nil || score < bestCandidate!.score {
                bestCandidate = (node, score)
            }
        }

        return bestCandidate.map { MeshNodeMatch(node: $0.node, kind: .derived) }
    }

    /// Computes a derivation distance score if `bssid` is plausibly a radio BSSID derived from `base`,
    /// or returns `nil` if unrelated. Lower score = closer match.
    private static func derivedDistance(base: [UInt8], bssid: [UInt8]) -> Int? {
        guard base.count == 6, bssid.count == 6 else { return nil }

        // OUI bytes 1..2 must match for the same vendor hardware
        guard base[1] == bssid[1], base[2] == bssid[2] else {
            return nil
        }

        // Compare the 24-bit NIC portion (bytes 3..5) so last-octet rollovers (e.g. :ff -> :01) match cleanly
        let baseNIC = (Int(base[3]) << 16) | (Int(base[4]) << 8) | Int(base[5])
        let bssidNIC = (Int(bssid[3]) << 16) | (Int(bssid[4]) << 8) | Int(bssid[5])
        let nicDelta = abs(baseNIC - bssidNIC)
        guard nicDelta <= 15 else { return nil }

        // Octet 0 must either match exactly, differ only in the IEEE LAA bit (0x02),
        // or share the same upper nibble with unicast bit (0x01) unset (e.g. Nest/Google/UniFi multi-BSSID masks).
        let byte0Exact = (base[0] == bssid[0])
        let byte0LAACompat = (base[0] & ~0x02) == (bssid[0] & ~0x02)
        let byte0UpperNibbleCompat = ((base[0] & 0xF0) == (bssid[0] & 0xF0)) && ((bssid[0] & 0x01) == 0)

        guard byte0Exact || byte0LAACompat || byte0UpperNibbleCompat else {
            return nil
        }

        // Prefer exact byte 0 -> LAA-only flip -> upper-nibble derivation, then smallest NIC delta
        let byte0Penalty = byte0Exact ? 0 : (byte0LAACompat ? 16 : 32)
        return byte0Penalty + nicDelta
    }
}
