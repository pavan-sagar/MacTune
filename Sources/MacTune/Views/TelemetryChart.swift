import SwiftUI
import AppKit

struct TelemetryChart: View {
    let points: [HistoryPoint]

    private let minTemp: Double = 45
    private let maxTemp: Double = 100
    private let gutter: CGFloat = 27

    var body: some View {
        GeometryReader { geometry in
            let plot = CGRect(
                x: gutter,
                y: 4,
                width: max(10, geometry.size.width - gutter - 2),
                height: max(10, geometry.size.height - 20)
            )

            ZStack(alignment: .topLeading) {
                temperatureGrid(in: plot)

                if points.isEmpty {
                    Text("Collecting samples")
                        .font(MTFont.sans(10.5, .regular))
                        .foregroundColor(T.textMuted)
                        .position(x: plot.midX, y: plot.midY)
                } else {
                    areaPath(in: plot)
                        .fill(T.accent.opacity(0.055))

                    linePath(in: plot)
                        .stroke(T.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                    if let lastPoint = points.last {
                        let point = position(for: lastPoint, in: plot)
                        Circle()
                            .fill(T.accent)
                            .frame(width: 5, height: 5)
                            .overlay(Circle().strokeBorder(T.surface, lineWidth: 1.5))
                            .position(point)
                    }

                }

                timeLabels(in: plot)
            }
        }
    }

    // MARK: - Geometry

    private func position(for sample: HistoryPoint, in plot: CGRect) -> CGPoint {
        let count = max(1, points.count - 1)
        let index = points.firstIndex(where: { $0.id == sample.id }) ?? 0
        let x = plot.minX + CGFloat(index) / CGFloat(count) * plot.width
        let clamped = min(maxTemp, max(minTemp, sample.tempC))
        let y = plot.maxY - CGFloat((clamped - minTemp) / (maxTemp - minTemp)) * plot.height
        return CGPoint(x: x, y: y)
    }

    private func linePath(in plot: CGRect) -> Path {
        var path = Path()
        for (index, sample) in points.enumerated() {
            let x = plot.minX + CGFloat(index) / CGFloat(max(1, points.count - 1)) * plot.width
            let clamped = min(maxTemp, max(minTemp, sample.tempC))
            let y = plot.maxY - CGFloat((clamped - minTemp) / (maxTemp - minTemp)) * plot.height
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }

    private func areaPath(in plot: CGRect) -> Path {
        var path = linePath(in: plot)
        guard points.count > 1 else { return path }
        path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        path.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        path.closeSubpath()
        return path
    }

    private func temperatureGrid(in plot: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach([60, 80, 100], id: \.self) { value in
                let y = plot.maxY - CGFloat((Double(value) - minTemp) / (maxTemp - minTemp)) * plot.height

                Rectangle()
                    .fill(T.chartGrid)
                    .frame(width: plot.width, height: 1)
                    .offset(x: plot.minX, y: y)

                Text("\(value)°")
                    .font(MTFont.mono(8.5, .regular))
                    .foregroundColor(T.textMuted)
                    .position(x: gutter - 9, y: y)
            }
        }
    }

    private func timeLabels(in plot: CGRect) -> some View {
        HStack {
            Text(points.first.map { Fmt.clock($0.time) } ?? "—")
            Spacer()
            Text("now")
        }
        .font(MTFont.mono(8.5, .regular))
        .foregroundColor(T.textMuted)
        .frame(width: plot.width)
        .offset(x: plot.minX, y: plot.maxY + 5)
    }

}
