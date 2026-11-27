import SwiftUI

struct Hairline: View {
    var horizontal = true
    var opacity: Double = 0.07
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(opacity))
            .frame(width: horizontal ? nil : 1, height: horizontal ? 1 : nil)
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = T.cardPadding
    var radius: CGFloat = T.radiusCard
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(T.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(T.hairline, lineWidth: 1)
            )
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(MTFont.sans(12.5, .medium))
            .foregroundColor(T.textPrimary)
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                Circle()
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
            )
    }
}

struct Keycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(MTFont.mono(9.5, .regular))
            .foregroundColor(T.textMuted)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.white.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(T.hairline, lineWidth: 1)
            )
    }
}

struct GhostButton: View {
    let title: String
    var icon: String? = nil
    var keycap: String? = nil
    var compact = false
    var enabled = true
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 10 : 11, weight: .regular))
                }
                Text(title)
                    .font(MTFont.sans(compact ? 11 : 11.5, .medium))
                if let keycap {
                    Keycap(text: keycap)
                        .padding(.leading, 1)
                }
            }
            .foregroundColor(enabled ? T.textSecondary : T.textMuted)
            .padding(.horizontal, compact ? 8 : 10)
            .frame(height: compact ? 24 : 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering && enabled ? T.surfaceHover : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(hovering && enabled ? T.hairlineStrong : T.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var enabled = true
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                }
                Text(title)
                    .font(MTFont.sans(12, .medium))
            }
            .foregroundColor(T.onAccent)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: T.radiusControl, style: .continuous)
                    .fill(hovering ? T.accentHover : T.accent)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.6)
    }
}

struct LabeledValue: View {
    let label: String
    let value: String
    var monoSize: CGFloat = 24
    var valueColor: Color = T.textPrimary
    var suffix: String? = nil
    var suffixColor: Color = T.textMuted

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(MTFont.sans(10.5, .regular))
                .foregroundColor(T.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(MTFont.mono(monoSize, .medium))
                    .foregroundColor(valueColor)
                if let suffix {
                    Text(suffix)
                        .font(MTFont.mono(11, .regular))
                        .foregroundColor(suffixColor)
                }
            }
        }
    }
}

/// A thin horizontal divider used between rows inside a card.
struct InsetDivider: View {
    var leading: CGFloat = 16
    var body: some View {
        Rectangle()
            .fill(T.hairlineSoft)
            .frame(height: 1)
            .padding(.leading, leading)
    }
}

struct EmptyStateLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(T.textMuted)
            Text(text)
                .font(MTFont.sans(11.5, .regular))
                .foregroundColor(T.textMuted)
        }
    }
}


struct SafetyPill: View {
    let label: String
    let tone: SafetyTone

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: tone.icon)
                .font(.system(size: 8.5, weight: .regular))
            Text(label)
                .font(MTFont.sans(9, .medium))
                .lineLimit(1)
        }
        .foregroundColor(tone == .safe ? T.textSecondary : T.textMuted)
        .padding(.horizontal, 5)
        .frame(height: 16)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(T.hairline, lineWidth: 1)
        )
    }
}
