import SwiftUI

struct MemoryPanel: View {
    @EnvironmentObject private var model: AppModel

    private var memory: MemorySnapshot { model.system.memory }

    private var availableBytes: UInt64 {
        memory.total > memory.used ? memory.total - memory.used : 0
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Text("Memory")
                        .font(MTFont.sans(12.5, .medium))
                        .foregroundColor(T.textPrimary)
                    Spacer()
                    StatusDot(color: memory.pressure.color, size: 5)
                    Text(memory.pressure.label)
                        .font(MTFont.sans(10.5, .medium))
                        .foregroundColor(memory.pressure.color)
                }

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Fmt.gigabytes(memory.used))
                        .font(MTFont.mono(24, .medium))
                        .foregroundColor(T.textPrimary)
                    Text("of \(Fmt.gigabytes(memory.total))")
                        .font(MTFont.mono(10.5, .regular))
                        .foregroundColor(T.textMuted)
                    Spacer()
                }

                bar
                caption
            }
        }
    }

    private var bar: some View {
        Canvas { context, size in
            guard memory.total > 0 else { return }
            let total = CGFloat(memory.total)
            let compressed = min(memory.compressed, memory.used)
            let regular = max(0, memory.used - compressed)
            let segments: [(UInt64, Color)] = [
                (regular, T.textSecondary.opacity(0.45)),
                (compressed, T.accent),
                (availableBytes, Color.white.opacity(0.065))
            ]

            var offset: CGFloat = 0
            for (bytes, color) in segments {
                let width = CGFloat(bytes) / total * size.width
                if width > 0.5 {
                    context.fill(
                        Path(CGRect(x: offset, y: 0, width: max(0, width - 1), height: size.height)),
                        with: .color(color)
                    )
                }
                offset += width
            }
        }
        .frame(height: 6)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }

    private var caption: some View {
        HStack(spacing: 5) {
            Text(memory.pressure == .normal ? "Memory is healthy" : "Freeing it up will help")
                .font(MTFont.sans(9.5, .regular))
                .foregroundColor(T.textMuted)
            Spacer()
            Text("\(Fmt.memoryCompact(availableBytes)) free")
                .font(MTFont.mono(9.5, .regular))
                .foregroundColor(T.textMuted)
        }
    }
}
