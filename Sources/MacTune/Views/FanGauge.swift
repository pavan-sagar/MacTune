import SwiftUI

struct FanGauge: View {
    let rpm: Int?
    let available: Bool
    var maxRPM: Double = 6500

    private var fraction: Double {
        guard let rpm, available else { return 0 }
        return min(1, max(0, Double(rpm) / maxRPM))
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width / 2, y: size.height * 0.52)
            let radius = min(size.width * 0.335, size.height * 0.36)
            let startAngle = 135.0
            let sweep = 270.0

            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(
                        T.hairlineStrong,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round)
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(startAngle))
                    .position(center)

                Circle()
                    .trim(from: 0, to: 0.75 * fraction)
                    .stroke(
                        available ? T.accent : T.textMuted.opacity(0.4),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round)
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(startAngle))
                    .position(center)

                Canvas { context, _ in
                    var minor = Path()
                    var major = Path()

                    for index in 0...27 {
                        let angle = (startAngle + sweep * Double(index) / 27.0) * .pi / 180.0
                        let majorTick = index % 4 == 0
                        let outer = radius + 9
                        let inner = outer - (majorTick ? 6 : 3)

                        let start = CGPoint(
                            x: center.x + cos(angle) * outer,
                            y: center.y + sin(angle) * outer
                        )
                        let end = CGPoint(
                            x: center.x + cos(angle) * inner,
                            y: center.y + sin(angle) * inner
                        )

                        if majorTick {
                            major.move(to: start)
                            major.addLine(to: end)
                        } else {
                            minor.move(to: start)
                            minor.addLine(to: end)
                        }
                    }

                    context.stroke(minor, with: .color(.white.opacity(0.15)), lineWidth: 1)
                    context.stroke(major, with: .color(.white.opacity(0.30)), lineWidth: 1)
                }

                if available, let rpm, rpm > 0 {
                    let tipAngle = (startAngle + sweep * fraction) * .pi / 180.0
                    Circle()
                        .fill(T.accent)
                        .frame(width: 5, height: 5)
                        .overlay(Circle().strokeBorder(T.surface, lineWidth: 1.5))
                        .position(
                            x: center.x + cos(tipAngle) * radius,
                            y: center.y + sin(tipAngle) * radius
                        )
                }

                VStack(spacing: 0) {
                    Text("fan")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                        .padding(.bottom, 1)
                    Text(available ? Fmt.rpm(rpm) : "—")
                        .font(MTFont.mono(31, .medium))
                        .foregroundColor(available ? T.textPrimary : T.textMuted)
                    Text("rpm")
                        .font(MTFont.mono(10, .regular))
                        .foregroundColor(T.textMuted)
                }
                .position(x: center.x, y: center.y - 4)

                Text("1,200 idle · 6,500 max")
                    .font(MTFont.mono(9, .regular))
                    .foregroundColor(T.textMuted)
                    .position(x: center.x, y: size.height - 7)
            }
        }
    }
}
