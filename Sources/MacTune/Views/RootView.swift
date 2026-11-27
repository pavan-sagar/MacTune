import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: T.gap) {
            VStack(spacing: T.gap) {
                InstrumentPanel()
                    .frame(height: 320)
                FindingsPanel()
            }

            VStack(spacing: T.gap) {
                MemoryPanel()
                    .frame(height: 148)
                ActionsPanel()
                SafetyGuidePanel()
                    .frame(height: 172)
            }
            .frame(width: 320)
        }
        .padding(.horizontal, T.gutter)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T.bg)
        .alert(item: $model.pendingKill) { finding in
            Alert(
                title: Text(alertTitle(for: finding)),
                message: Text(alertMessage(for: finding)),
                primaryButton: .destructive(Text(finding.actionTitle.isEmpty ? "Close" : finding.actionTitle)) {
                    model.confirmKill()
                },
                secondaryButton: .cancel(Text("Cancel"))
            )
        }
        .sheet(isPresented: $model.isShowingAllProcesses) {
            AllProcessesSheet()
                .environmentObject(model)
        }
    }

    private func alertTitle(for finding: Finding) -> String {
        finding.confirmTitle.isEmpty ? "\(finding.actionTitle) this item?" : finding.confirmTitle
    }

    private func alertMessage(for finding: Finding) -> String {
        if finding.root {
            return "\(finding.detail)\n\nThis is safe. macOS asks for administrator approval and brings the process back if it is needed."
        }
        return "\(finding.detail)\n\nThis is safe. Unsaved work in the affected app or tab may be lost."
    }
}
