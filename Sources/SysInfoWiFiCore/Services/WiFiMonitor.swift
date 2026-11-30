import CoreWLAN
import Foundation

public struct RawWiFiReading: Sendable {
    public let interfaceName: String
    public let isPowerOn: Bool
    public let isConnected: Bool
    public let ssid: String?
    public let bssid: String?
    public let rssi: Int?
    public let noise: Int?
    public let transmitRateMbps: Double?
    public let channelNumber: Int?
    public let channelBand: String?
    public let channelWidth: String?
    public let phyMode: String?
    public let security: String?
    public let countryCode: String?
}

public final class WiFiMonitor: @unchecked Sendable {
    public init() {}

    public func readCurrent() -> RawWiFiReading {
        guard let interface = CWWiFiClient.shared().interface() else {
            return RawWiFiReading(
                interfaceName: "en0",
                isPowerOn: false,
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
                countryCode: nil
            )
        }

        let name = interface.interfaceName ?? "en0"
        let powerOn = interface.powerOn()
        let channel = interface.wlanChannel()
        let rssiRaw = interface.rssiValue()
        let noiseRaw = interface.noiseMeasurement()
        let txRaw = interface.transmitRate()

        let connected = powerOn && (channel != nil || txRaw > 0 || (rssiRaw != 0 && rssiRaw > -120))

        guard connected else {
            return RawWiFiReading(
                interfaceName: name,
                isPowerOn: powerOn,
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
                countryCode: nil
            )
        }

        let rssi = (rssiRaw != 0 && rssiRaw > -128) ? rssiRaw : nil
        let noise = (noiseRaw != 0 && noiseRaw > -128) ? noiseRaw : nil
        let tx = txRaw > 0 ? txRaw : nil

        let bandString = channel.flatMap { Self.formatBand($0.channelBand) }
        let widthString = channel.flatMap { Self.formatWidth($0.channelWidth) }
        let phyString = Self.formatPHYMode(interface.activePHYMode())
        let securityString = Self.formatSecurity(interface.security())

        return RawWiFiReading(
            interfaceName: name,
            isPowerOn: powerOn,
            isConnected: true,
            ssid: TextSanitizer.sanitizeNetworkIdentifier(interface.ssid()),
            bssid: TextSanitizer.sanitizeNetworkIdentifier(interface.bssid(), maxLength: 32),
            rssi: rssi,
            noise: noise,
            transmitRateMbps: tx,
            channelNumber: channel?.channelNumber,
            channelBand: bandString,
            channelWidth: widthString,
            phyMode: phyString,
            security: securityString,
            countryCode: interface.countryCode()
        )
    }

    private static func formatBand(_ band: CWChannelBand) -> String? {
        switch band.rawValue {
        case 1: return "2.4 GHz"
        case 2: return "5 GHz"
        case 3: return "6 GHz"
        default: return nil
        }
    }

    private static func formatWidth(_ width: CWChannelWidth) -> String? {
        switch width.rawValue {
        case 1: return "20 MHz"
        case 2: return "40 MHz"
        case 3: return "80 MHz"
        case 4: return "160 MHz"
        case 5: return "320 MHz"
        default: return nil
        }
    }

    private static func formatPHYMode(_ mode: CWPHYMode) -> String? {
        switch mode.rawValue {
        case 1: return "802.11a"
        case 2: return "802.11b"
        case 3: return "802.11g"
        case 4: return "Wi-Fi 4"
        case 5: return "Wi-Fi 5"
        case 6: return "Wi-Fi 6"
        case 7: return "Wi-Fi 7"
        default: return nil
        }
    }

    private static func formatSecurity(_ security: CWSecurity) -> String? {
        switch security {
        case .none: return "Open"
        case .WEP: return "WEP"
        case .wpaPersonal: return "WPA Personal"
        case .wpaPersonalMixed: return "WPA/WPA2 Personal"
        case .wpa2Personal: return "WPA2 Personal"
        case .personal: return "WPA Personal"
        case .dynamicWEP: return "Dynamic WEP"
        case .wpaEnterprise: return "WPA Enterprise"
        case .wpaEnterpriseMixed: return "WPA/WPA2 Enterprise"
        case .wpa2Enterprise: return "WPA2 Enterprise"
        case .enterprise: return "WPA Enterprise"
        case .wpa3Personal: return "WPA3 Personal"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .wpa3Transition: return "WPA2/WPA3"
        case .OWE: return "OWE"
        case .oweTransition: return "OWE Transition"
        case .unknown: return "Unknown"
        @unknown default: return "Protected"
        }
    }
}
