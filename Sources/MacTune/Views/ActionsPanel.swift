import SwiftUI

struct ActionsPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                header

                Group {
                    InsetDivider(leading: 16)

                    fixRow(
                        icon: "wind",
                    title: "Free up memory",
                    subtitle: "Reclaims temporary memory. Nothing closes.",
                    buttonTitle: "Free memory",
                    keycap: "⌘P",
                    busyKey: "purge"
                    ) {
                        model.purgeMemory()
                    }

                    InsetDivider(leading: 16)

                    fixRow(
                        icon: "magnifyingglass",
                    title: "Pause Spotlight",
                    subtitle: spotlightSubtitle,
                    buttonTitle: spotlightPaused ? "Resume" : "Pause",
                    keycap: "⌘L",
                    busyKey: "spotlight"
                    ) {
                        model.toggleSpotlight()
                    }

                    InsetDivider(leading: 16)

                    fixRow(
                        icon: "network",
                    title: "Refresh network lookup",
                    subtitle: "Clears a stale cache. Safe to run anytime.",
                    buttonTitle: "Refresh",
                    keycap: "⌘D",
                    busyKey: "dns"
                    ) {
                        model.flushDNS()
                    }

                    InsetDivider(leading: 16)
                }

                detailsRow

                Spacer(minLength: 0)
                statusFooter
            }
        }
    }

    private var spotlightPaused: Bool {
        model.spotlightPausedUntil != nil
    }

    private var spotlightSubtitle: String {
        if let until = model.spotlightPausedUntil {
            return "Resumes on its own at \(Fmt.clock(until))."
        }
        return "Stops indexing for 15 minutes, then resumes."
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Quick fixes")
                .font(MTFont.sans(12.5, .medium))
                .foregroundColor(T.textPrimary)
            Spacer()
            Text("safe changes only")
                .font(MTFont.sans(9.5, .regular))
                .foregroundColor(T.textMuted)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func fixRow(
        icon: String,
        title: String,
        subtitle: String,
        buttonTitle: String,
        keycap: String,
        busyKey: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(T.textSecondary)
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(MTFont.sans(12, .medium))
                    .foregroundColor(T.textPrimary)
                Text(subtitle)
                    .font(MTFont.sans(10, .regular))
                    .foregroundColor(T.textMuted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            GhostButton(
                title: buttonTitle,
                keycap: keycap,
                compact: true,
                enabled: !model.isBusy(busyKey),
                action: action
            )
        }
        .padding(.horizontal, 16)
        .frame(height: 68)
    }

    private var detailsRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "list.bullet")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(T.textMuted)
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text("Technical details")
                    .font(MTFont.sans(11.5, .medium))
                    .foregroundColor(T.textSecondary)
                Text("All processes and numbers")
                    .font(MTFont.sans(9.5, .regular))
                    .foregroundColor(T.textMuted)
                    .lineLimit(1)
            }

            Spacer()

            GhostButton(title: "Open", compact: true) {
                model.isShowingAllProcesses = true
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    private var statusFooter: some View {
        VStack(spacing: 0) {
            Hairline(opacity: 0.05)
            HStack(spacing: 6) {
                if let status = model.status {
                    Image(systemName: statusIcon(status.kind))
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundColor(T.textMuted)
                    Text(status.text)
                        .font(MTFont.sans(10.5, .regular))
                        .foregroundColor(status.kind == .error ? T.textPrimary : T.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(status.text)
                    Spacer(minLength: 4)
                    Button {
                        model.status = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .regular))
                            .foregroundColor(T.textMuted)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                } else {
                    Image(systemName: "shield")
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundColor(T.textMuted)
                    Text("Nothing runs automatically")
                        .font(MTFont.sans(10, .regular))
                        .foregroundColor(T.textMuted)
                    Spacer()
                    Keycap(text: "⌘K")
                    Text("closes selected")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 34)
        }
    }

    private func statusIcon(_ kind: StatusMessage.Kind) -> String {
        switch kind {
        case .success: return "checkmark.circle"
        case .error: return "exclamationmark.circle"
        case .info: return "info.circle"
        }
    }
}

struct SafetyGuidePanel: View {
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                Text("What the labels mean")
                    .font(MTFont.sans(12.5, .medium))
                    .foregroundColor(T.textPrimary)

                guideRow(
                    icon: "checkmark.shield",
                    title: "Safe to close",
                    detail: "Apps and helpers you started. MacTune restarts nothing."
                )

                guideRow(
                    icon: "lock.shield",
                    title: "Leave it running",
                    detail: "macOS needs these. MacTune will not close them."
                )

                guideRow(
                    icon: "arrow.clockwise",
                    title: "Safe to restart",
                    detail: "macOS brings it back on its own."
                )
            }
        }
    }

    private func guideRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(T.textMuted)
                .frame(width: 14, height: 14)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(MTFont.sans(10.5, .medium))
                    .foregroundColor(T.textSecondary)
                Text(detail)
                    .font(MTFont.sans(9.5, .regular))
                    .foregroundColor(T.textMuted)
                    .lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
