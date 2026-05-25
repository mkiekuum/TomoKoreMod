import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ConversionViewModel()
    @ObservedObject private var settings = AppSettings.shared
    @State private var selection: SidebarSection? = .convert

    var body: some View {
        ZStack {
            LayeredGlassBackground()

            HStack(alignment: .top, spacing: AppSpacing.large) {
                GlassSidebar(selection: $selection)
                    .frame(width: 220)

                Group {
                    switch selection ?? .convert {
                    case .convert:
                        ConvertView(viewModel: viewModel)
                    case .library:
                        ImageLibraryView(conversionViewModel: viewModel) {
                            selection = .convert
                        }
                    case .settings:
                        SettingsView(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(AppSpacing.large)
        }
        .onAppear { LaunchLog.append("SwiftUI window loaded") }
        .task {
            await settings.load()
            viewModel.applySettings(settings)
        }
        .frame(minWidth: 980, minHeight: 680)
    }
}

private struct GlassSidebar: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: SidebarSection?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.large) {
            HStack(spacing: 12) {
                BrandLogoView(size: .sidebar)
                Text("TomoKoreMod")
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)

            VStack(spacing: AppSpacing.small) {
                ForEach(SidebarSection.allCases) { section in
                    SidebarGlassItem(
                        section: section,
                        isSelected: (selection ?? .convert) == section
                    ) {
                        selection = section
                    }
                }
            }

            Spacer()
        }
        .padding(AppSpacing.medium)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(AppTheme.sidebar(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.panel, style: .continuous)
                .strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
        }
    }
}

private struct SidebarGlassItem: View {
    let section: SidebarSection
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.medium) {
                Image(systemName: section.symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.medium)
            .frame(height: 40)
            .frame(maxWidth: .infinity)
            .background(isSelected ? AppTheme.selectedFill(colorScheme) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                    .strokeBorder(isSelected ? AppTheme.border(colorScheme, opacity: 0.10) : Color.clear, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
    }

    private var title: String {
        switch section {
        case .convert: return Localization.t("Converter")
        case .library: return Localization.t("Library")
        case .settings: return Localization.t("Settings")
        }
    }
}

struct ConvertView: View {
    @ObservedObject var viewModel: ConversionViewModel
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                headerCard
                importCard
                conversionSettingsCard
                actionCard
                queueCard
            }
            .padding(.trailing, AppSpacing.small)
            .frame(maxWidth: 1180, alignment: .leading)
        }
        .scrollIndicators(.visible)
    }

    private var headerCard: some View {
        GlassCard(tint: .cyan) {
            VStack(alignment: .leading, spacing: AppSpacing.small) {
                HStack(alignment: .top, spacing: AppSpacing.medium) {
                    BrandLogoView(size: .header)
                    VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                        Text("TomoKoreMod \(Localization.t("Converter"))")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text(Localization.t("Convert images, Canvas, and UgcTex files for Tomokore workflows."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(alignment: .top, spacing: AppSpacing.small) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(Localization.t("Image square notice"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, AppSpacing.xsmall)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var importCard: some View {
        GlassCard(title: Localization.t("Import"), systemImage: "tray.and.arrow.down", tint: .blue) {
            DropZoneView(viewModel: viewModel)
        }
    }

    private var conversionSettingsCard: some View {
        GlassCard(title: Localization.t("Conversion Settings"), systemImage: "slider.horizontal.3", tint: .indigo) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                HStack(alignment: .top, spacing: AppSpacing.xlarge) {
                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        FieldLabel(Localization.t("Conversion Mode"))
                        Picker(Localization.t("Conversion Mode"), selection: $viewModel.selectedMode) {
                            ForEach(ConversionMode.allCases) { mode in
                                Text(Localization.t(mode.rawValue)).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: 420, alignment: .leading)

                        VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                            FieldLabel(Localization.t("Output Folder"))
                            HStack(spacing: AppSpacing.small) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(outputDirectoryTitle)
                                        .font(.callout.weight(.semibold))
                                        .lineLimit(1)
                                    Text(outputDirectoryDetail)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .frame(maxWidth: 360, alignment: .leading)
                                .help(viewModel.outputDirectory.path)
                                IconGlassButton(systemImage: "folder", help: Localization.t("Choose Folder")) {
                                    viewModel.chooseOutputDirectory()
                                }
                                IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal Output Folder")) {
                                    viewModel.revealOutputFolder()
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.medium) {
                        VStack(alignment: .leading, spacing: AppSpacing.small) {
                            FieldLabel(Localization.t("Output Base Name"))
                            TextField(Localization.t("Optional"), text: $viewModel.outputBaseName)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 320)
                        }

                        Toggle(isOn: Binding(get: {
                            viewModel.autoImportOutputs
                        }, set: { newValue in
                            viewModel.autoImportOutputs = newValue
                            settings.autoImportOutputsToLibrary = newValue
                        })) {
                            Text(Localization.t("Automatically import outputs to Library"))
                        }
                    }
                    .frame(minWidth: 260, maxWidth: 340, alignment: .leading)
                }
            }
        }
    }

    private var queueCard: some View {
        GlassCard(title: Localization.t("Queue"), systemImage: "list.bullet.rectangle", tint: .purple) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                HStack(spacing: AppSpacing.medium) {
                    Label("\(Localization.t("Total files")): \(viewModel.queue.count)", systemImage: "doc.on.doc")
                    Label("\(Localization.t("Selected files")): \(viewModel.selectedCount)", systemImage: "checkmark.circle")
                    Spacer()
                    IconGlassButton(systemImage: "checkmark.circle", help: Localization.t("Select All")) { viewModel.selectAll() }
                        .disabled(viewModel.queue.isEmpty || viewModel.isRunning)
                    IconGlassButton(systemImage: "circle", help: Localization.t("Deselect All")) { viewModel.deselectAll() }
                        .disabled(viewModel.queue.isEmpty || viewModel.isRunning)
                    IconGlassButton(systemImage: "minus.circle", help: Localization.t("Remove Selected")) { viewModel.removeSelected() }
                        .disabled(viewModel.selectedCount == 0 || viewModel.isRunning)
                    IconGlassButton(systemImage: "trash", help: Localization.t("Clear Queue"), role: .destructive) { viewModel.clearQueue() }
                        .disabled(viewModel.queue.isEmpty || viewModel.isRunning)
                }
                .font(.callout)

                if viewModel.queue.isEmpty {
                    EmptyGlassState(
                        icon: "tray",
                        title: Localization.t("No files queued"),
                        subtitle: Localization.t("Drop or choose files to get started")
                    )
                    .frame(minHeight: 96)
                } else {
                    LazyVStack(spacing: AppSpacing.small) {
                        ForEach(Array(viewModel.queue.enumerated()), id: \.element.id) { pair in
                            QueueFileRow(
                                item: pair.element,
                                isSelected: Binding(
                                    get: { viewModel.queue[pair.offset].isSelected },
                                    set: { viewModel.queue[pair.offset].isSelected = $0 }
                                ),
                                reveal: { viewModel.reveal($0) }
                            )
                        }
                    }
                }
            }
        }
    }

    private var actionCard: some View {
        GlassCard(title: Localization.t("Conversion"), systemImage: "play.circle", tint: .green) {
            VStack(alignment: .leading, spacing: AppSpacing.medium) {
                HStack(alignment: .center, spacing: AppSpacing.medium) {
                    PrimaryActionButton(
                        title: Localization.t("Start Conversion"),
                        systemImage: "play.fill",
                        isDisabled: viewModel.selectedCount == 0 || viewModel.isRunning
                    ) {
                        Task { await viewModel.startConversion() }
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.small) {
                        ProgressView(value: viewModel.progress)
                        Text("\(Localization.t("Current file")): \(currentFileNameText)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                HStack(spacing: AppSpacing.medium) {
                    StatusCount(label: Localization.t("Success"), value: viewModel.successCount, color: .green)
                    StatusCount(label: Localization.t("Failed"), value: viewModel.failureCount, color: .red)
                    StatusCount(label: Localization.t("Skipped"), value: viewModel.skippedMessages.count, color: .secondary)
                    Spacer()
                    Text(viewModel.statusMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private var currentFileNameText: String {
        viewModel.currentFileName == "Idle" ? Localization.t("Idle") : viewModel.currentFileName
    }

    private var outputDirectoryTitle: String {
        if viewModel.outputDirectory.standardizedFileURL.path == AppSettings.desktopDirectory.standardizedFileURL.path {
            return Localization.t("Desktop")
        }
        let name = viewModel.outputDirectory.lastPathComponent
        return name.isEmpty ? viewModel.outputDirectory.path : name
    }

    private var outputDirectoryDetail: String {
        viewModel.outputDirectory.standardizedFileURL.path == AppSettings.desktopDirectory.standardizedFileURL.path
            ? AppSettings.desktopDirectory.path
            : viewModel.outputDirectory.path
    }
}

private struct QueueFileRow: View {
    let item: QueuedFile
    @Binding var isSelected: Bool
    let reveal: (String) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.medium) {
            Button { isSelected.toggle() } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help(Localization.t("Select"))

            FileTypeBadge(item.fileType)

            VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                Text(item.url.lastPathComponent)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.url.path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let error = item.error, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: AppSpacing.medium)
            StatusBadge(status: item.status)

            if let output = item.outputPath {
                IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal in Finder")) {
                    reveal(output)
                }
            }
        }
        .padding(AppSpacing.medium)
        .appGlassCard(radius: AppRadius.medium, tint: Color.white.opacity(0.4), strokeOpacity: 0.10)
    }
}

private struct FieldLabel: View {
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

private struct StatusCount: View {
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(spacing: AppSpacing.small) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(label): \(value)")
                .font(.callout.weight(.semibold))
        }
    }
}
