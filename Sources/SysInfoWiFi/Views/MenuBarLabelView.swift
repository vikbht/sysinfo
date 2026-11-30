import SwiftUI
import SysInfoWiFiCore

struct MenuBarLabelView: View {
    let snapshot: WiFiSnapshot
    let mode: MenuBarDisplayMode

    var body: some View {
        HStack(spacing: 4) {
            wifiIcon
            if let text = snapshot.menuBarText(for: mode) {
                Text(text)
                    .font(.system(size: 12, weight: .medium, design: .default).monospacedDigit())
            }
        }
    }

    @ViewBuilder
    private var wifiIcon: some View {
        if !snapshot.isPowerOn || !snapshot.isConnected {
            Image(systemName: "wifi.slash")
        } else {
            Image(systemName: "wifi", variableValue: signalVariableValue)
        }
    }

    private var signalVariableValue: Double {
        switch snapshot.quality {
        case .excellent, .good:
            return 1.0
        case .fair:
            return 0.68
        case .weak:
            return 0.34
        case .offline:
            return 0.0
        }
    }
}
