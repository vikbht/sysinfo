import SwiftUI
import SysInfoWiFiCore

struct SignalSparklineView: View {
    let history: [SignalHistoryPoint]
    let isConnected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Signal vs Noise (60s)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 10) {
                    legendItem(color: .blue, label: "Signal")
                    legendItem(color: .orange, label: "Noise")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Canvas { context, size in
                let minDb: Double = -100
                let maxDb: Double = -35
                let labelWidth: CGFloat = 28
                let plotWidth = max(1, size.width - labelWidth)
                let topPad: CGFloat = 6
                let bottomPad: CGFloat = 6
                let plotHeight = max(1, size.height - topPad - bottomPad)

                func yFor(_ db: Double) -> CGFloat {
                    let clamped = max(minDb, min(maxDb, db))
                    let norm = (clamped - minDb) / (maxDb - minDb)
                    return size.height - bottomPad - CGFloat(norm) * plotHeight
                }

                // Horizontal reference grid lines
                let gridLevels: [Double] = [-45, -70, -95]
                for level in gridLevels {
                    let y = yFor(level)
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: y))
                    guide.addLine(to: CGPoint(x: plotWidth - 4, y: y))
                    context.stroke(
                        guide,
                        with: .color(.secondary.opacity(0.22)),
                        style: StrokeStyle(lineWidth: 0.75, dash: [2, 3])
                    )

                    let label = Text("\(Int(level))")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                    context.draw(
                        label,
                        at: CGPoint(x: plotWidth + 12, y: y),
                        anchor: .center
                    )
                }

                guard isConnected, history.count >= 2 else {
                    let msg = isConnected ? "Collecting samples…" : "No active Wi-Fi signal"
                    let text = Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    context.draw(text, at: CGPoint(x: plotWidth / 2, y: size.height / 2), anchor: .center)
                    return
                }

                let count = history.count
                let step = plotWidth / CGFloat(max(1, count - 1))

                func drawSeries(values: [Double], color: Color, fillOpacity: Double) {
                    var line = Path()
                    var fill = Path()

                    for (index, value) in values.enumerated() {
                        let x = CGFloat(index) * step
                        let y = yFor(value)
                        if index == 0 {
                            line.move(to: CGPoint(x: x, y: y))
                            fill.move(to: CGPoint(x: x, y: size.height - bottomPad))
                            fill.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            line.addLine(to: CGPoint(x: x, y: y))
                            fill.addLine(to: CGPoint(x: x, y: y))
                        }
                    }

                    if let lastIndex = values.indices.last {
                        fill.addLine(to: CGPoint(x: CGFloat(lastIndex) * step, y: size.height - bottomPad))
                        fill.closeSubpath()
                    }

                    context.fill(fill, with: .color(color.opacity(fillOpacity)))
                    context.stroke(
                        line,
                        with: .color(color),
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                    )
                }

                drawSeries(
                    values: history.map { Double($0.noise) },
                    color: .orange,
                    fillOpacity: 0.10
                )
                drawSeries(
                    values: history.map { Double($0.rssi) },
                    color: .blue,
                    fillOpacity: 0.16
                )
            }
            .frame(height: 68)
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1)
                .fill(color)
                .frame(width: 8, height: 2.5)
            Text(label)
        }
    }
}
