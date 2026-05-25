import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: ConversionViewModel
    @ObservedObject var settings = AppSettings.shared

    @State private var isSaving = false
    @State private var statusMessage = ""
    @State private var showResetConfirmation = false

    @State private var isInstalling = false
    @State private var installOutput = ""

    @State private var isSelfTesting = false
    @State private var selfTestOutput = ""
    @State private var dependencyStatus: [String: String] = [:]

    @State private var isExporting = false
    @State private var exportPath = ""
    @State private var showLogs = false
    @State private var logText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                headerCard
                aboutCard
                appearanceCard
                conversionCard
                libraryCard
                maintenanceDiagnosticsCard
            }
            .padding(.trailing, AppSpacing.small)
            .frame(maxWidth: 1180, alignment: .leading)
        }
        .scrollIndicators(.visible)
        .task { await settings.load() }
        .onChange(of: settings.language) { _ in persistSettings() }
        .onChange(of: settings.theme) { _ in persistSettings() }
        .onChange(of: settings.outputDirectory) { _ in persistSettings() }
        .onChange(of: settings.autoImportOutputsToLibrary) { _ in persistSettings() }
        .onChange(of: settings.defaultConversionMode) { _ in persistSettings() }
        .onChange(of: settings.libraryViewMode) { _ in persistSettings() }
        .onChange(of: settings.showAdvancedOptions) { _ in persistSettings() }
        .onChange(of: settings.confirmBeforeRemove) { _ in persistSettings() }
        .onChange(of: settings.zstdCompressionLevel) { _ in persistSettings() }
        .alert(Localization.t("Reset Settings"), isPresented: $showResetConfirmation) {
            Button(Localization.t("Reset Settings"), role: .destructive) { Task { await resetSettings() } }
            Button(Localization.t("Cancel"), role: .cancel) { }
        } message: {
            Text(Localization.t("Confirm reset settings"))
        }
    }

    private var headerCard: some View {
        GlassCard(tint: .cyan) {
            HStack(alignment: .top, spacing: AppSpacing.large) {
                BrandLogoView(size: .header)
                VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                    Text(Localization.t("Settings"))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text(Localization.t("Manage language, output, library, and diagnostics."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: AppSpacing.small) {
                    HStack(spacing: AppSpacing.small) {
                        Button { Task { await saveSettings() } } label: {
                            Label(Localization.t("Save Settings"), systemImage: "checkmark.circle")
                        }
                        .buttonStyle(GlassButtonStyle(prominent: true, tint: .accentColor))
                        .disabled(isSaving)

                        Button(role: .destructive) { showResetConfirmation = true } label: {
                            Label(Localization.t("Reset Settings"), systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(GlassButtonStyle())
                        .disabled(isSaving)
                    }
                    HStack(spacing: AppSpacing.small) {
                        if isSaving { ProgressView().controlSize(.small) }
                        if !statusMessage.isEmpty {
                            Text(statusMessage)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private var aboutCard: some View {
        let versionText = appVersion == "1.0" ? Localization.t("Version 1.0") : "\(Localization.t("Version")) \(appVersion)"
        return GlassCard(title: Localization.t("App"), tint: .blue) {
            HStack(alignment: .center, spacing: AppSpacing.large) {
                BrandLogoView(size: .header)
                VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                    Text("TomoKoreMod")
                        .font(.title3.weight(.bold))
                    Text(versionText)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(Localization.t("A converter for Tomokore image, Canvas, and UgcTex workflows."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var appearanceCard: some View {
        GlassCard(title: Localization.t("Appearance"), systemImage: "switch.2", tint: .blue) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                HStack(alignment: .top, spacing: AppSpacing.xlarge) {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("Language"))
                        Picker(Localization.t("Language"), selection: $settings.language) {
                            Text("English").tag("en")
                            Text("中文").tag("zh")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 220)
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("Theme"))
                        Picker(Localization.t("Theme"), selection: $settings.theme) {
                            Text(Localization.t("Light")).tag("light")
                            Text(Localization.t("Dark")).tag("dark")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }

                    Spacer()
                }

                Toggle(Localization.t("Show advanced options"), isOn: $settings.showAdvancedOptions)
            }
        }
    }

    private var conversionCard: some View {
        GlassCard(title: Localization.t("Conversion"), systemImage: "arrow.triangle.2.circlepath", tint: .indigo) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                HStack(alignment: .top, spacing: AppSpacing.xlarge) {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("Default conversion mode"))
                        Picker(Localization.t("Default conversion mode"), selection: $settings.defaultConversionMode) {
                            Text(Localization.t("Texture/Canvas to PNG")).tag("texture_to_png")
                            Text(Localization.t("Image to Raw Canvas + UgcTex")).tag("png_to_raw_pair")
                            Text(Localization.t("Image to Compressed Canvas.zs + UgcTex.zs")).tag("png_to_compressed_pair")
                        }
                        .pickerStyle(.menu)
                        .frame(minWidth: 380, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("Default output folder"))
                        HStack(spacing: AppSpacing.small) {
                            Text(outputDirectoryText)
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(minWidth: 280, maxWidth: 460, alignment: .leading)
                            IconGlassButton(systemImage: "folder", help: Localization.t("Choose Folder")) { chooseOutputDirectory() }
                            IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Open output folder")) {
                                NSWorkspace.shared.open(settings.outputDirectory)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }

                Toggle(Localization.t("Auto import outputs to Library"), isOn: $settings.autoImportOutputsToLibrary)

                if settings.showAdvancedOptions {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel("\(Localization.t("Zstd compression level")): \(settings.zstdCompressionLevel)")
                        Stepper(value: $settings.zstdCompressionLevel, in: 1...22) {
                            Text("\(settings.zstdCompressionLevel)")
                                .monospacedDigit()
                        }
                        .frame(width: 120)
                    }
                }
            }
        }
    }

    private var libraryCard: some View {
        GlassCard(title: Localization.t("Library"), systemImage: "photo.on.rectangle", tint: .purple) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                HStack(alignment: .top, spacing: AppSpacing.xlarge) {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("View Mode"))
                        Picker(Localization.t("View Mode"), selection: $settings.libraryViewMode) {
                            Label(Localization.t("Grid"), systemImage: "square.grid.2x2").tag("grid")
                            Label(Localization.t("List"), systemImage: "list.bullet").tag("list")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 184)
                    }

                    Toggle(Localization.t("Confirm before remove"), isOn: $settings.confirmBeforeRemove)
                        .padding(.top, AppSpacing.xlarge)

                    Spacer()
                }

                HStack(spacing: AppSpacing.small) {
                    Button { NSWorkspace.shared.open(PythonBridge.shared.dataDirectory.appendingPathComponent("library", isDirectory: true)) } label: {
                        Label(Localization.t("Open library folder"), systemImage: "folder")
                    }
                    .buttonStyle(GlassButtonStyle())

                    Button { Task { await rebuildLibraryIndex() } } label: {
                        Label(Localization.t("Rebuild library index"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(GlassButtonStyle())
                }
            }
        }
    }

    private var maintenanceDiagnosticsCard: some View {
        GlassCard(title: Localization.t("Maintenance & Diagnostics"), systemImage: "stethoscope", tint: .green) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                VStack(alignment: .leading, spacing: AppSpacing.small) {
                    SettingsPathRow(label: Localization.t("Python Path"), value: pythonPathText)
                    SettingsPathRow(label: Localization.t("Virtual Environment"), value: virtualEnvironmentText)
                }

                HStack(spacing: AppSpacing.small) {
                    Button { Task { await installDependencies() } } label: {
                        Label(Localization.t("Install / Repair Dependencies"), systemImage: "wrench.and.screwdriver")
                    }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(isInstalling)

                    Button { Task { await runSelfTest() } } label: {
                        Label(Localization.t("Self Test"), systemImage: "checkmark.seal")
                    }
                    .buttonStyle(GlassButtonStyle())
                    .disabled(isSelfTesting)

                    if isInstalling || isSelfTesting { ProgressView().controlSize(.small) }
                }

                if !dependencyStatus.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        SettingsFieldLabel(Localization.t("Dependency status"))
                        ForEach(dependencyStatus.keys.sorted(), id: \.self) { key in
                            HStack {
                                Text(key)
                                Spacer()
                                Text(dependencyStatus[key] ?? "")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.callout)
                        }
                    }
                }

                if !installOutput.isEmpty { DiagnosticText(installOutput) }
                if !selfTestOutput.isEmpty { DiagnosticText(selfTestOutput) }

                HStack(spacing: AppSpacing.small) {
                    Button {
                        showLogs.toggle()
                        if showLogs { refreshLogText() }
                    } label: {
                        Label(Localization.t(showLogs ? "Hide Logs" : "Show Logs"), systemImage: showLogs ? "eye.slash" : "eye")
                    }
                    .buttonStyle(GlassButtonStyle())

                    IconGlassButton(systemImage: "arrow.clockwise", help: Localization.t("Refresh Logs")) { refreshLogText() }
                    IconGlassButton(systemImage: "trash", help: Localization.t("Clear Logs"), role: .destructive) { Task { await clearLogs() } }
                    IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal Log File")) { AppLog.reveal() }
                    IconGlassButton(systemImage: "square.and.arrow.up", help: Localization.t("Export Diagnostics")) { Task { await exportDiagnostics() } }

                    if isExporting { ProgressView().controlSize(.small) }
                    if !exportPath.isEmpty {
                        Text(exportPath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }

                if showLogs {
                    TextEditor(text: $logText)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 220)
                        .scrollContentBackground(.hidden)
                        .background(AppTheme.recessed(colorScheme))
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                            .strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
                        }
                }
            }
        }
    }

    private func saveSettings() async {
        isSaving = true
        statusMessage = ""
        defer { isSaving = false }
        do {
            try await settings.save()
            viewModel.outputDirectory = settings.outputDirectory
            viewModel.autoImportOutputs = settings.autoImportOutputsToLibrary
            viewModel.selectedMode = ConversionMode.fromPythonMode(settings.defaultConversionMode)
            statusMessage = Localization.t("Settings saved")
        } catch {
            statusMessage = error.localizedDescription
            AppLog.append("Settings save failed: \(error.localizedDescription)")
        }
    }

    private func persistSettings() {
        Task { await saveSettings() }
    }

    private func resetSettings() async {
        isSaving = true
        statusMessage = ""
        defer { isSaving = false }
        do {
            _ = try await PythonBridge.shared.resetSettings()
            await settings.load()
            viewModel.outputDirectory = settings.outputDirectory
            viewModel.autoImportOutputs = settings.autoImportOutputsToLibrary
            viewModel.selectedMode = ConversionMode.fromPythonMode(settings.defaultConversionMode)
            statusMessage = Localization.t("Settings reset")
        } catch {
            statusMessage = error.localizedDescription
            AppLog.append("Reset settings failed: \(error.localizedDescription)")
        }
    }

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = settings.outputDirectory
        if panel.runModal() == .OK, let url = panel.url {
            settings.outputDirectory = url
        }
    }

    private var outputDirectoryText: String {
        settings.outputDirectory.standardizedFileURL.path == AppSettings.desktopDirectory.standardizedFileURL.path
            ? Localization.t("Desktop")
            : settings.outputDirectory.path
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var pythonPathText: String {
        PythonBridge.shared.currentPythonURL?.path ?? Localization.t("No Python interpreter found")
    }

    private var virtualEnvironmentText: String {
        PythonBridge.shared.venvExists
            ? "\(Localization.t("Installed")): \(PythonBridge.shared.venvPython.path)"
            : Localization.t("Python environment not installed. Please click Install / Repair Dependencies.")
    }

    private func installDependencies() async {
        isInstalling = true
        installOutput = Localization.t("Installing")
        defer { isInstalling = false }
        do {
            installOutput = try await PythonBridge.shared.installOrRepairDependencies()
        } catch {
            installOutput = error.localizedDescription
            AppLog.append("Install failed: \(error.localizedDescription)")
        }
    }

    private func runSelfTest() async {
        isSelfTesting = true
        selfTestOutput = ""
        dependencyStatus.removeAll()
        defer { isSelfTesting = false }
        do {
            let response = try await PythonBridge.shared.selfTest()
            if let checks = response.checks {
                if let dependencies = checks["dependencies"]?.value as? [String: AnyCodable] {
                    for (key, value) in dependencies {
                        if let dict = value.value as? [String: AnyCodable] {
                            let ok = (dict["ok"]?.value as? Bool) ?? false
                            let version = (dict["version"]?.value as? String) ?? ""
                            dependencyStatus[key] = ok ? "OK \(version)" : Localization.t("Missing")
                        }
                    }
                }
                if let ddsOK = checks["dds_header_valid"]?.value as? Bool {
                    dependencyStatus["DDSHeader"] = ddsOK ? "OK" : Localization.t("Invalid")
                }
            }
            selfTestOutput = try await PythonBridge.shared.selfTestDiagnostics()
        } catch {
            selfTestOutput = error.localizedDescription
            AppLog.append("Self-test failed: \(error.localizedDescription)")
        }
    }

    private func rebuildLibraryIndex() async {
        do {
            let response = try await PythonBridge.shared.rebuildLibraryIndex()
            statusMessage = "\(Localization.t("Library index rebuilt")): \(response["count"] ?? 0)"
        } catch {
            statusMessage = error.localizedDescription
            AppLog.append("Rebuild library index failed: \(error.localizedDescription)")
        }
    }

    private func refreshLogText() {
        logText = AppLog.read()
    }

    private func clearLogs() async {
        do {
            try await PythonBridge.shared.clearLogs()
            AppLog.clear()
            refreshLogText()
        } catch {
            AppLog.append("Clear logs failed: \(error.localizedDescription)")
        }
    }

    private func exportDiagnostics() async {
        isExporting = true
        defer { isExporting = false }
        do {
            exportPath = try await PythonBridge.shared.exportDiagnostics()
        } catch {
            exportPath = error.localizedDescription
            AppLog.append("Export diagnostics failed: \(error.localizedDescription)")
        }
    }
}

private struct SettingsFieldLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct SettingsPathRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.medium) {
            Text(label)
                .font(.callout.weight(.semibold))
                .frame(width: 170, alignment: .leading)
            Text(value)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}

private struct DiagnosticText: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        ScrollView(.horizontal) {
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(AppSpacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 220, alignment: .leading)
        .background(AppTheme.recessed(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                .strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
        }
    }
}
