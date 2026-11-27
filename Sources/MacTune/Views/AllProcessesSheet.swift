import SwiftUI

struct AllProcessesSheet: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    private var filtered: [WireProcess] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return model.processes }
        return model.processes.filter { process in
            process.name.lowercased().contains(value)
                || process.path.lowercased().contains(value)
                || ProcessDisplay.friendlyName(process).lowercased().contains(value)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            systemStrip
            Hairline(opacity: 0.05)
            columnHeader
            Hairline(opacity: 0.05)

            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Text(model.processes.isEmpty ? "Waiting for process samples" : "No matching processes")
                        .font(MTFont.sans(12, .medium))
                        .foregroundColor(T.textSecondary)
                    Text("CPU is sampled every two seconds")
                        .font(MTFont.sans(10.5, .regular))
                        .foregroundColor(T.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(filtered) { process in
                            ProcessRow(process: process)
                            InsetDivider(leading: 20)
                        }
                    }
                }
            }

            Hairline(opacity: 0.05)
            footer
        }
        .frame(width: 760, height: 560)
        .background(T.bg)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Details")
                    .font(MTFont.sans(15, .medium))
                    .foregroundColor(T.textPrimary)
                Text("Every process, sorted by CPU")
                    .font(MTFont.sans(10, .regular))
                    .foregroundColor(T.textMuted)
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(T.textMuted)
                TextField("Filter processes", text: $query)
                    .textFieldStyle(.plain)
                    .font(MTFont.sans(11.5, .regular))
                    .foregroundColor(T.textPrimary)
            }
            .padding(.horizontal, 8)
            .frame(width: 220, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(T.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(T.hairline, lineWidth: 1)
            )

            GhostButton(title: "Done", compact: true) {
                model.isShowingAllProcesses = false
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    private var systemStrip: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text("CPU")
                    .font(MTFont.sans(9.5, .regular))
                    .foregroundColor(T.textMuted)
                Text("user \(Int(model.system.cpu.user.rounded()))% · system \(Int(model.system.cpu.system.rounded()))% · idle \(Int(model.system.cpu.idle.rounded()))%")
                    .font(MTFont.mono(9.5, .regular))
                    .foregroundColor(T.textSecondary)
                Spacer()
                if model.smc.ok {
                    Text("temp \(Fmt.temperature(model.smc.tempC))°C · fan \(Fmt.rpm(model.smc.fanRpm)) rpm")
                        .font(MTFont.mono(9.5, .regular))
                        .foregroundColor(T.textSecondary)
                } else {
                    Text("sensors offline")
                        .font(MTFont.sans(9.5, .regular))
                        .foregroundColor(T.textMuted)
                }
            }

            HStack(spacing: 6) {
                Text("Memory")
                    .font(MTFont.sans(9.5, .regular))
                    .foregroundColor(T.textMuted)
                Text("\(Fmt.memoryCompact(model.system.memory.wired)) wired · \(Fmt.memoryCompact(model.system.memory.active)) active · \(Fmt.memoryCompact(model.system.memory.compressed)) compressed")
                    .font(MTFont.mono(9.5, .regular))
                    .foregroundColor(T.textSecondary)
                Spacer()
                Text("swap \(Fmt.memoryCompact(model.system.memory.swapUsed))")
                    .font(MTFont.mono(9.5, .regular))
                    .foregroundColor(T.textSecondary)
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
    }

    private var columnHeader: some View {
        HStack(spacing: 10) {
            Text("Process")
            Spacer()
            Text("Safety")
                .frame(width: 116, alignment: .leading)
            Text("CPU")
                .frame(width: 56, alignment: .trailing)
            Text("Memory")
                .frame(width: 70, alignment: .trailing)
            Spacer().frame(width: 86)
        }
        .font(MTFont.sans(9.5, .regular))
        .foregroundColor(T.textMuted)
        .padding(.horizontal, 20)
        .frame(height: 28)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
                .font(.system(size: 9.5, weight: .regular))
                .foregroundColor(T.textMuted)
            Text("Locked processes keep macOS running. MacTune will not close them.")
                .font(MTFont.sans(10, .regular))
                .foregroundColor(T.textMuted)
            Spacer()
            Text("\(filtered.count) shown")
                .font(MTFont.mono(9.5, .regular))
                .foregroundColor(T.textMuted)
        }
        .padding(.horizontal, 20)
        .frame(height: 38)
    }
}

private struct ProcessRow: View {
    @EnvironmentObject private var model: AppModel
    let process: WireProcess

    @State private var hovering = false

    private var safety: ProcessSafety {
        ProcessDisplay.safety(for: process)
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ProcessDisplay.friendlyName(process))
                    .font(MTFont.sans(12, .medium))
                    .foregroundColor(T.textPrimary)
                    .lineLimit(1)
                Text(process.path)
                    .font(MTFont.mono(8.5, .regular))
                    .foregroundColor(T.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            SafetyPill(
                label: safety.label,
                tone: safety.isSafe ? .safe : .locked
            )
            .frame(width: 116, alignment: .leading)

            Text(Fmt.cpu(process.cpu))
                .font(MTFont.mono(10.5, .regular))
                .foregroundColor(T.textSecondary)
                .frame(width: 56, alignment: .trailing)

            Text(Fmt.memoryCompact(process.rss))
                .font(MTFont.mono(10.5, .regular))
                .foregroundColor(T.textSecondary)
                .frame(width: 70, alignment: .trailing)

            Group {
                if safety.isSafe {
                    GhostButton(
                        title: safety == .safeRestart ? "Restart" : "Close",
                        compact: true,
                        enabled: !model.isBusy("kill")
                    ) {
                        model.isShowingAllProcesses = false
                        model.requestTerminate(process: process)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundColor(T.textMuted)
                        .help("macOS needs this process")
                }
            }
            .frame(width: 86, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
        .background(hovering ? T.rowHover : Color.clear)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
