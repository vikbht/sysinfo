import AppKit
import CoreLocation
import Foundation

public enum LocationAuthorizationState: String, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case restricted

    public var isAuthorized: Bool { self == .authorized }
}

@MainActor
public final class LocationAuthManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    public private(set) var state: LocationAuthorizationState = .notDetermined
    public var onStatusChange: (@MainActor (LocationAuthorizationState) -> Void)?

    public override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.delegate = self
        state = Self.mapStatus(manager.authorizationStatus)
    }

    public func requestPermission() {
        if state == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if state == .denied || state == .restricted {
            openLocationSettings()
        }
    }

    public func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            let mapped = Self.mapStatus(status)
            self.state = mapped
            self.onStatusChange?(mapped)
        }
    }

    private static func mapStatus(_ status: CLAuthorizationStatus) -> LocationAuthorizationState {
        switch status {
        case .authorized, .authorizedAlways:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }
}
