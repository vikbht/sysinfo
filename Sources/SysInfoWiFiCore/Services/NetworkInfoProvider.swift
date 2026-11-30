import Darwin
import Foundation
import SystemConfiguration

public struct NetworkAddresses: Sendable, Equatable {
    public let localIPv4: String?
    public let gatewayIPv4: String?

    public init(localIPv4: String?, gatewayIPv4: String?) {
        self.localIPv4 = localIPv4
        self.gatewayIPv4 = gatewayIPv4
    }
}

public final class NetworkInfoProvider: Sendable {
    public init() {}

    public func readAddresses(interfaceName: String) -> NetworkAddresses {
        let localIP = Self.readLocalIPv4(interfaceName: interfaceName)
        let gatewayIP = Self.readGatewayIPv4(interfaceName: interfaceName)
        return NetworkAddresses(localIPv4: localIP, gatewayIPv4: gatewayIP)
    }

    public static func isValidIPv4(_ address: String) -> Bool {
        var sinAddr = in_addr()
        return address.withCString { cString in
            inet_pton(AF_INET, cString, &sinAddr) == 1
        }
    }

    private static func readLocalIPv4(interfaceName: String) -> String? {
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
               addr.pointee.sa_family == UInt8(AF_INET)
            {
                var addrIn = UnsafeRawPointer(addr).loadUnaligned(as: sockaddr_in.self)
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addrIn.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: bytes, as: UTF8.self)
                    if isValidIPv4(ip) {
                        return ip
                    }
                }
            }
            cursor = entry.ifa_next
        }

        return nil
    }

    private static func readGatewayIPv4(interfaceName: String) -> String? {
        guard let store = SCDynamicStoreCreate(nil, "com.sysinfo.wifi" as CFString, nil, nil) else {
            return nil
        }

        // First check global IPv4 state if its PrimaryInterface matches
        if let globalDict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] {
            let primaryIface = globalDict["PrimaryInterface"] as? String
            if primaryIface == interfaceName,
               let router = globalDict["Router"] as? String,
               isValidIPv4(router)
            {
                return router
            }
        }

        // Next inspect per-service IPv4 states to find the router bound specifically to interfaceName
        if let serviceKeys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv4" as CFString) as? [String] {
            for key in serviceKeys {
                if let dict = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                   let iface = dict["InterfaceName"] as? String,
                   iface == interfaceName,
                   let router = dict["Router"] as? String,
                   isValidIPv4(router)
                {
                    return router
                }
            }
        }

        // Fallback to global router if valid IPv4
        if let globalDict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           let router = globalDict["Router"] as? String,
           isValidIPv4(router)
        {
            return router
        }

        return nil
    }
}
