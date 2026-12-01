import AppKit
import SwiftUI
import SysInfoWiFiCore

struct MenuBarLabelView: View {
    let snapshot: WiFiSnapshot
    let mode: MenuBarDisplayMode

    var body: some View {
        let healthSeverity = snapshot.isConnected ? snapshot.latency.health.severity : .healthy

        if mode == .throughput && snapshot.isConnected {
            let down = "↓" + ByteRateFormatter.formatCompact(snapshot.throughput.downloadBytesPerSec)
            let up = "↑" + ByteRateFormatter.formatCompact(snapshot.throughput.uploadBytesPerSec)
            Image(
                nsImage: StackedThroughputImageRenderer.render(
                    signalValue: signalVariableValue,
                    healthSeverity: healthSeverity,
                    top: down,
                    bottom: up
                )
            )
        } else {
            HStack(spacing: 4) {
                wifiIcon(healthSeverity: healthSeverity)
                if let text = snapshot.menuBarText(for: mode) {
                    Text(text)
                        .font(.system(size: 12, weight: .medium, design: .default).monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder
    private func wifiIcon(healthSeverity: HealthSeverity) -> some View {
        if !snapshot.isPowerOn || !snapshot.isConnected {
            Image(systemName: "wifi.slash")
        } else if healthSeverity != .healthy {
            Image(systemName: "wifi.exclamationmark")
                .symbolRenderingMode(.palette)
                .foregroundStyle(
                    healthSeverity == .critical ? Color.red : Color.orange,
                    Color.primary
                )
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

/// Renders a concrete 2x Retina template NSImage combining the Wi-Fi symbol and stacked ↓/↑ speeds.
/// Returning a single rasterized Image avoids SwiftUI MenuBarExtra dropping secondary Image views.
@MainActor
enum StackedThroughputImageRenderer {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 9.0, weight: .semibold)
    private static let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
    private static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byClipping
        return style
    }()

    static func render(
        signalValue: Double,
        healthSeverity: HealthSeverity,
        top: String,
        bottom: String
    ) -> NSImage {
        let widthPt: CGFloat = 68
        let heightPt: CGFloat = 22
        let scale: CGFloat = 2.0
        let pixelWidth = Int(widthPt * scale)
        let pixelHeight = Int(heightPt * scale)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(size: NSSize(width: widthPt, height: heightPt))
        }
        rep.size = NSSize(width: widthPt, height: heightPt)

        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            context.imageInterpolation = .high

            // Left: dynamic Wi-Fi SF Symbol, switching to wifi.exclamationmark when latency/loss degrades
            let symbolImage: NSImage?
            if healthSeverity != .healthy {
                symbolImage = NSImage(
                    systemSymbolName: "wifi.exclamationmark",
                    accessibilityDescription: "Wi-Fi Warning"
                )?.withSymbolConfiguration(symbolConfig)
            } else {
                symbolImage = NSImage(
                    systemSymbolName: "wifi",
                    variableValue: signalValue,
                    accessibilityDescription: "Wi-Fi"
                )?.withSymbolConfiguration(symbolConfig)
            }

            if let symbol = symbolImage {
                let symSize = symbol.size
                let symRect = NSRect(
                    x: max(0, (19 - symSize.width) / 2.0),
                    y: (heightPt - symSize.height) / 2.0,
                    width: symSize.width,
                    height: symSize.height
                )
                symbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }

            // Right: stacked download (top) over upload (bottom)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black,
                .paragraphStyle: paragraphStyle
            ]

            let textX: CGFloat = 20
            let textW: CGFloat = widthPt - textX - 1
            let topRect = NSRect(x: textX, y: 11.0, width: textW, height: 10.5)
            let bottomRect = NSRect(x: textX, y: 0.5, width: textW, height: 10.5)

            (top as NSString).draw(in: topRect, withAttributes: attributes)
            (bottom as NSString).draw(in: bottomRect, withAttributes: attributes)

            NSGraphicsContext.restoreGraphicsState()
        }

        let image = NSImage(size: NSSize(width: widthPt, height: heightPt))
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }
}
