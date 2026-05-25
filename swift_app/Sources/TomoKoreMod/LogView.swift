import AppKit
import SwiftUI

struct LogView: View {
    @State private var logText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Localization.t("Show Logs"))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(AppLog.logURL.path)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                IconGlassButton(systemImage: "arrow.clockwise", help: Localization.t("Refresh Logs")) { load() }
                IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal Log File")) { AppLog.reveal() }
                IconGlassButton(systemImage: "trash", help: Localization.t("Clear Logs"), role: .destructive) {
                    AppLog.clear()
                    load()
                }
            }

            TextEditor(text: $logText)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
        }
        .padding(24)
        .onAppear(perform: load)
    }

    private func load() {
        logText = AppLog.read()
    }
}