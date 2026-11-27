import SwiftUI

struct InstrumentPanel: View {
    @EnvironmentObject private var model: AppModel

    private var health: HealthState { model.healthState }
    private var temperatureColor: Color {
        guard let temp = model.smc.tempC else { return T.textMuted }
        if temp >= 88 { return T.bad }
        if temp >= 78 { return T.warn }
        return T.textPrimary
    }

    private var liveColor: Color {
        if model.isDemo || model.smc.ok { return T.good }
        return T.warn
    }

    private var anyBusy: Bool {
        model.isBusy("kill") || model.isBusy("purge") || model.isBusy("spotlight") || model.isBusy("cooldown")
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                header
                summary
                instrument
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            StatusDot(color: health.color, size: 9)
            Text(health.label)
                .font(MTFont.sans(21, .medium))
                .foregroundColor(health.color)

            Spacer()

            if let title = model.recommendedTitle {
                PrimaryButton(
                    title: title,
                    icon: model.recommendedIcon,
                    enabled: !anyBusy
                ) {
                    model.performRecommended()
                }
            }
        }
        .frame(height: 30)
    }

    private var summary: some View {
        Text(model.healthSummary)
            .font(MTFont.sans(12, .regular))
            .foregroundColor(T.textSecondary)
            .lineSpacing(1.5)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var instrument: some View {
        HStack(alignment: .top, spacing: 16) {
            FanGauge(
                rpm: model.smc.fanRpm,
                available: model.smc.ok && model.smc.hasAnyReading
            )
            .frame(width: 190, height: 196)

            Rectangle()
                .fill(T.hairlineSoft)
                .frame(width: 1, height: 196)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 24) {
                    LabeledValue(
                        label: "Temperature",
                        value: Fmt.temperature(model.smc.tempC),
                        monoSize: 28,
                        valueColor: temperatureColor,
                        suffix: model.smc.tempC == nil ? nil : "°C"
                    )

                    LabeledValue(
                        label: "CPU",
                        value: "\(Int(model.smoothedCPU.rounded()))",
                        monoSize: 24,
                        valueColor: T.textPrimary,
                        suffix: "%"
                    )

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        StatusDot(color: liveColor, size: 5)
                        Text(model.isDemo ? "Demo" : model.smcStatusText)
                            .font(MTFont.sans(10, .regular))
                            .foregroundColor(T.textMuted)
                    }
                    .help(model.smc.error ?? "Sampled every two seconds")
                }

                TelemetryChart(points: model.history)
                    .frame(height: 96)

                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(T.accent)
                        .frame(width: 9, height: 2)
                    Text("Temperature, last 4 minutes")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                    Spacer()
                }

                HStack(spacing: 5) {
                    Text("Memory")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                    Text("\(Fmt.gigabytes(model.system.memory.used)) of \(Fmt.gigabytes(model.system.memory.total))")
                        .font(MTFont.mono(9.5, .regular))
                        .foregroundColor(T.textSecondary)
                    Text("·")
                        .font(MTFont.sans(9, .regular))
                        .foregroundColor(T.textMuted.opacity(0.6))
                    Text(model.findings.isEmpty ? "nothing to review" : "\(model.findings.count) to review")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
