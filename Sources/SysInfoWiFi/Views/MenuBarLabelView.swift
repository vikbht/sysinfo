import AppKit
import SwiftUI
import SysInfoWiFiCore

struct MenuBarLabelView: View {
    let snapshot: WiFiSnapshot
    let mode: MenuBarDisplayMode

    var body: some View {
        HStack(spacing: 4) {
            wifiIcon
            if mode == .throughput && snapshot.isConnected {
                let down = "↓" + ByteRateFormatter.formatCompact(snapshot.throughput.downloadBytesPerSec)
                let up = "↑" + ByteRateFormatter.formatCompact(snapshot.throughput.uploadBytesPerSec)
                Image(nsImage: StackedThroughputImageRenderer.render(top: down, bottom: up))
            } else if let text = snapshot.menuBarText(for: mode) {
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

/// Renders a crisp Retina template NSImage with stacked download/upload speeds for the macOS menu bar.
@MainActor
enum StackedThroughputImageRenderer {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .medium)
    private static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byClipping
        return style
    }()

    static func render(top: String, bottom: String) -> NSImage {
        let width: CGFloat = 46
        let height: CGFloat = 22
        let size = NSSize(width: width, height: height)

        let image = NSImage(size: size, flipped: false) { rect in
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
                .paragraphStyle: paragraphStyle
            ]

            let topRect = NSRect(x: 0, y: 10.5, width: rect.width, height: 10.5)
            let bottomRect = NSRect(x: 0, y: 1.0, width: rect.width, height: 10.5)

            (top as NSString).draw(in: topRect, withAttributes: attributes)
            (bottom as NSString).draw(in: bottomRect, withAttributes: attributes)
            return true
        }

        // Template rendering lets macOS automatically adapt to Light/Dark menu bar tinting
        image.isTemplate = true
        return image
    }
}
