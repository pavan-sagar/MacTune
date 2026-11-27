import SwiftUI

struct FindingsPanel: View {
    @EnvironmentObject private var model: AppModel

    private var countLabel: String {
        switch model.findings.count {
        case 0: return "nothing to review"
        case 1: return "1 issue"
        default: return "\(model.findings.count) issues"
        }
    }

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                header

                if model.findings.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.findings) { finding in
                            FindingRow(finding: finding)
                            if finding.id != model.findings.last?.id {
                                InsetDivider(leading: 16)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                Hairline(opacity: 0.05)
                HStack(spacing: 5) {
                    Image(systemName: "shield")
                        .font(.system(size: 8.5, weight: .regular))
                        .foregroundColor(T.textMuted)
                    Text("Updates every 2 seconds · nothing closes without you")
                        .font(MTFont.sans(9, .regular))
                        .foregroundColor(T.textMuted)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 18)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("What needs attention")
                .font(MTFont.sans(12.5, .medium))
                .foregroundColor(T.textPrimary)
            Text(countLabel)
                .font(MTFont.sans(10.5, .regular))
                .foregroundColor(T.textMuted)

            Spacer()

            Button {
                model.isShowingAllProcesses = true
            } label: {
                Text("Details")
                    .font(MTFont.sans(10.5, .medium))
                    .foregroundColor(T.textMuted)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Keycap(text: "⌘R")
                .help("Refresh")
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(T.textMuted)
            Text("Nothing needs attention")
                .font(MTFont.sans(12, .medium))
                .foregroundColor(T.textSecondary)
            Text("Your Mac is running within range")
                .font(MTFont.sans(10.5, .regular))
                .foregroundColor(T.textMuted)

            VStack(spacing: 3) {
                Text("MacTune is watching CPU, memory, fan speed and temperature.")
                Text("A safe next step will appear here if something changes.")
            }
            .font(MTFont.sans(10, .regular))
            .foregroundColor(T.textMuted.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 16)
    }
}

private struct FindingRow: View {
    @EnvironmentObject private var model: AppModel
    let finding: Finding

    @State private var hovering = false

    private var isSelected: Bool {
        model.selectedFindingID == finding.id
    }

    private var busyKey: String? {
        switch finding.action {
        case .terminate: return "kill"
        case .pauseSpotlight, .resumeSpotlight: return "spotlight"
        case .coolDown: return "cooldown"
        case .openDisplays, .none: return nil
        }
    }

    private var isBusy: Bool {
        guard let busyKey else { return false }
        return model.isBusy(busyKey)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(color: finding.severity.color, size: 5)
                .padding(.top, 6)

            Image(systemName: finding.icon)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(T.textSecondary)
                .frame(width: 18, height: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(finding.title)
                        .font(MTFont.sans(12.5, .medium))
                        .foregroundColor(T.textPrimary)
                        .lineLimit(1)

                    SafetyPill(label: finding.safetyLabel, tone: finding.safety)
                }

                Text(finding.detail)
                    .font(MTFont.sans(10.5, .regular))
                    .foregroundColor(T.textMuted)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Group {
                if finding.canPerformAction {
                    GhostButton(
                        title: finding.actionTitle,
                        compact: true,
                        enabled: !isBusy
                    ) {
                        model.select(finding)
                        perform()
                    }
                } else {
                    Color.clear
                }
            }
            .frame(width: 100, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(height: 60)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? T.selection : (hovering ? T.rowHover : Color.clear))
                .padding(.horizontal, 6)
        )
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(T.accent)
                    .frame(width: 2)
                    .padding(.vertical, 9)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.select(finding)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private func perform() {
        switch finding.action {
        case .terminate:
            model.requestTerminate(finding)
        case .pauseSpotlight, .resumeSpotlight:
            model.toggleSpotlight()
        case .coolDown:
            model.coolDown()
        case .openDisplays:
            model.openDisplaySettings()
        case .none:
            break
        }
    }
}
