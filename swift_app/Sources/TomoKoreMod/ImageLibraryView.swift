import AppKit
import SwiftUI

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all
    case images
    case png
    case jpeg
    case webp
    case bmp
    case tiff
    case canvas
    case ugctex
    case compressed

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .all: return "All"
        case .images: return "Images"
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .webp: return "WEBP"
        case .bmp: return "BMP"
        case .tiff: return "TIFF"
        case .canvas: return "Canvas"
        case .ugctex: return "UgcTex"
        case .compressed: return "Compressed"
        }
    }

    func matches(_ item: LibraryItem) -> Bool {
        let type = item.fileType.lowercased()
        switch self {
        case .all: return true
        case .images: return type.hasPrefix("image_")
        case .png: return type == "image_png"
        case .jpeg: return type == "image_jpeg"
        case .webp: return type == "image_webp"
        case .bmp: return type == "image_bmp"
        case .tiff: return type == "image_tiff"
        case .canvas: return type.hasPrefix("canvas")
        case .ugctex: return type.hasPrefix("ugctex")
        case .compressed: return type.hasSuffix("_zs")
        }
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case name
    case type
    case size

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .name: return "Name"
        case .type: return "Type"
        case .size: return "Size"
        }
    }
}

struct ImageLibraryView: View {
    @ObservedObject var conversionViewModel: ConversionViewModel
    @ObservedObject private var settings = AppSettings.shared
    let switchToConverter: () -> Void
    @State private var items: [LibraryItem] = []
    @State private var isLoading = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var statusMessage = ""
    @State private var selectedIDs: Set<String> = []
    @State private var searchQuery = ""
    @State private var filter: LibraryFilter = .all
    @State private var sort: LibrarySort = .newest
    @State private var showRemoveConfirmation = false

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 250), spacing: AppSpacing.large, alignment: .top)]

    init(conversionViewModel: ConversionViewModel, switchToConverter: @escaping () -> Void) {
        self._conversionViewModel = ObservedObject(wrappedValue: conversionViewModel)
        self.switchToConverter = switchToConverter
    }

    private var filteredItems: [LibraryItem] {
        var result = items
        if !searchQuery.isEmpty {
            result = result.filter {
                fileName($0).localizedCaseInsensitiveContains(searchQuery)
                    || $0.libraryPath.localizedCaseInsensitiveContains(searchQuery)
                    || $0.originalPath.localizedCaseInsensitiveContains(searchQuery)
            }
        }
        result = result.filter { filter.matches($0) }
        switch sort {
        case .newest: result.sort { $0.createdAt > $1.createdAt }
        case .oldest: result.sort { $0.createdAt < $1.createdAt }
        case .name: result.sort { fileName($0).localizedCaseInsensitiveCompare(fileName($1)) == .orderedAscending }
        case .type: result.sort { $0.fileType < $1.fileType }
        case .size: result.sort { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                headerCard
                toolbarCard
                filtersCard
                if !selectedIDs.isEmpty { selectionBar }
                contentCard
            }
            .padding(.trailing, AppSpacing.small)
            .frame(maxWidth: 1180, alignment: .leading)
        }
        .scrollIndicators(.visible)
        .task { await loadItems() }
        .alert(Localization.t("Remove"), isPresented: $showRemoveConfirmation) {
            Button(Localization.t("Remove"), role: .destructive) { Task { await removeSelectedConfirmed() } }
            Button(Localization.t("Cancel"), role: .cancel) { }
        } message: {
            Text(Localization.t("Are you sure?"))
        }
    }

    private var headerCard: some View {
        GlassCard(tint: .cyan) {
            HStack(alignment: .top, spacing: AppSpacing.medium) {
                BrandLogoView(size: .header)
                VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                    Text(Localization.t("Library"))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    Text(Localization.t("Imported assets and conversion results."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(text: "\(filteredItems.count)/\(items.count)", color: .blue)
            }
        }
    }

    private var toolbarCard: some View {
        GlassCard(title: Localization.t("Library Actions"), systemImage: "square.grid.2x2", tint: .blue) {
            HStack(spacing: AppSpacing.medium) {
                Menu {
                    Button { chooseFilesToImport() } label: {
                        Label(Localization.t("Import Files or Folders"), systemImage: "folder.badge.plus")
                    }
                    Button { Task { await importOutputs() } } label: {
                        Label(Localization.t("Import Conversion Outputs"), systemImage: "tray.and.arrow.down")
                    }
                } label: {
                    Label(Localization.t("Import"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(GlassButtonStyle(prominent: true, tint: .accentColor))

                Button { Task { await loadItems() } } label: {
                    Label(Localization.t("Refresh"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(isLoading || isWorking)

                Spacer()
                if isLoading || isWorking { ProgressView().controlSize(.small) }
                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private var filtersCard: some View {
        GlassCard(title: Localization.t("Filters"), systemImage: "line.3.horizontal.decrease.circle", tint: .indigo) {
            HStack(spacing: AppSpacing.medium) {
                TextField(Localization.t("Search"), text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 220, maxWidth: 340)

                Picker(Localization.t("Type Filter"), selection: $filter) {
                    ForEach(LibraryFilter.allCases) { value in
                        Text(Localization.t(value.titleKey)).tag(value)
                    }
                }
                .pickerStyle(.menu)
                .frame(minWidth: 150)

                Picker(Localization.t("Sort"), selection: $sort) {
                    ForEach(LibrarySort.allCases) { value in
                        Text(Localization.t(value.titleKey)).tag(value)
                    }
                }
                .pickerStyle(.menu)
                .frame(minWidth: 132)

                Picker(Localization.t("View Mode"), selection: Binding(get: {
                    settings.libraryViewMode
                }, set: { newValue in
                    settings.libraryViewMode = newValue
                    Task { try? await settings.save() }
                })) {
                    Label(Localization.t("Grid"), systemImage: "square.grid.2x2").tag("grid")
                    Label(Localization.t("List"), systemImage: "list.bullet").tag("list")
                }
                .pickerStyle(.segmented)
                .frame(width: 184)

                Spacer()
            }
        }
    }

    private var selectionBar: some View {
        GlassCard(tint: .green) {
            HStack(spacing: AppSpacing.medium) {
                Label("\(Localization.t("Selected items")): \(selectedIDs.count)", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                Spacer()

                Button {
                    addSelectedToQueue()
                } label: {
                    Label(Localization.t("Add Selected to Queue"), systemImage: "plus.square.on.square")
                }
                .buttonStyle(GlassButtonStyle(prominent: true))
                .disabled(isWorking)

                IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal")) { revealSelected() }
                IconGlassButton(systemImage: "trash", help: Localization.t("Remove"), role: .destructive) {
                    if settings.confirmBeforeRemove { showRemoveConfirmation = true } else { Task { await removeSelectedConfirmed() } }
                }
                IconGlassButton(systemImage: "xmark.circle", help: Localization.t("Deselect")) { selectedIDs.removeAll() }
            }
        }
    }

    private var contentCard: some View {
        GlassCard(title: Localization.t("Assets"), systemImage: "rectangle.stack", tint: .purple) {
            VStack(alignment: .leading, spacing: AppSpacing.large) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }

                if isLoading && items.isEmpty {
                    ProgressView(Localization.t("Loading library"))
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else if filteredItems.isEmpty {
                    EmptyGlassState(
                        icon: "photo.on.rectangle.angled",
                        title: Localization.t("No library items"),
                        subtitle: Localization.t("Import files to get started")
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                } else if settings.libraryViewMode == "grid" {
                    LazyVGrid(columns: columns, spacing: AppSpacing.large) {
                        ForEach(filteredItems) { item in
                            LibraryGridCard(
                                item: item,
                                isSelected: selectedIDs.contains(item.id),
                                toggleSelection: { toggleSelection(item) },
                                reveal: { URL(fileURLWithPath: item.libraryPath).revealInFinder() },
                                remove: { requestRemove(item) }
                            )
                        }
                    }
                } else {
                    LazyVStack(spacing: AppSpacing.small) {
                        ForEach(filteredItems) { item in
                            LibraryListRow(
                                item: item,
                                isSelected: selectedIDs.contains(item.id),
                                toggleSelection: { toggleSelection(item) },
                                reveal: { URL(fileURLWithPath: item.libraryPath).revealInFinder() },
                                remove: { requestRemove(item) }
                            )
                        }
                    }
                }
            }
        }
    }

    private func chooseFilesToImport() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            Task {
                isWorking = true
                defer { isWorking = false }
                for url in panel.urls {
                    do {
                        _ = try await PythonBridge.shared.importToLibrary(input: url)
                    } catch {
                        AppLog.append("Import error: \(error.localizedDescription)")
                    }
                }
                statusMessage = Localization.t("Library import finished")
                await loadItems()
            }
        }
    }

    private func importOutputs() async {
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await PythonBridge.shared.importOutputs()
            statusMessage = Localization.t("Library import finished")
            await loadItems()
        } catch {
            errorMessage = error.localizedDescription
            AppLog.append("Import outputs failed: \(error.localizedDescription)")
        }
    }

    private func loadItems() async {
        isLoading = true
        errorMessage = nil
        do {
            items = try await PythonBridge.shared.listLibrary()
            selectedIDs = selectedIDs.intersection(Set(items.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
            AppLog.append("Library load failed: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func toggleSelection(_ item: LibraryItem) {
        if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
    }

    private func revealSelected() {
        let urls = items.filter { selectedIDs.contains($0.id) }.map { URL(fileURLWithPath: $0.libraryPath) }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    private func requestRemove(_ item: LibraryItem) {
        if settings.confirmBeforeRemove {
            selectedIDs = [item.id]
            showRemoveConfirmation = true
        } else {
            Task { await remove(item) }
        }
    }

    private func removeSelectedConfirmed() async {
        guard !selectedIDs.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        for id in selectedIDs {
            do {
                _ = try await PythonBridge.shared.removeLibraryItem(id: id)
            } catch {
                AppLog.append("Remove failed: \(error.localizedDescription)")
            }
        }
        selectedIDs.removeAll()
        statusMessage = Localization.t("Removed")
        await loadItems()
    }

    private func remove(_ item: LibraryItem) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await PythonBridge.shared.removeLibraryItem(id: item.id)
            if response.ok {
                items.removeAll { $0.id == item.id }
                selectedIDs.remove(item.id)
                statusMessage = Localization.t("Removed")
            } else {
                errorMessage = response.error
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addSelectedToQueue() {
        let selectedItems = items.filter { selectedIDs.contains($0.id) }
        guard !selectedItems.isEmpty else { return }
        let beforeCount = conversionViewModel.queue.count
        let urls = selectedItems.map { URL(fileURLWithPath: $0.libraryPath) }
        conversionViewModel.addURLs(urls)
        let addedCount = conversionViewModel.queue.count - beforeCount
        let message = String(format: Localization.t("Added items to queue"), addedCount)
        statusMessage = message
        conversionViewModel.statusMessage = message
        selectedIDs.removeAll()
        switchToConverter()
    }

    private func fileName(_ item: LibraryItem) -> String {
        URL(fileURLWithPath: item.libraryPath).lastPathComponent
    }
}

private struct LibraryGridCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let item: LibraryItem
    let isSelected: Bool
    let toggleSelection: () -> Void
    let reveal: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.medium) {
            ZStack(alignment: .topLeading) {
                PreviewThumbnail(path: item.libraryPath, fileType: item.fileType)

                Button(action: toggleSelection) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .frame(width: 24, height: 24)
                        .background(AppTheme.card(colorScheme).opacity(0.94))
                        .clipShape(Circle())
                        .overlay {
                            Circle().strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .padding(AppSpacing.small)
                .help(Localization.t("Select"))
            }

            Text(URL(fileURLWithPath: item.libraryPath).lastPathComponent)
                .font(.headline)
                .lineLimit(2)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 40, alignment: .topLeading)

            FileTypeBadge(FileType.fromBackend(item.fileType))

            VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                Text("\(Localization.t("Size")): \(byteText(item.sizeBytes))")
                Text("\(Localization.t("Dimensions")): \(dimensionText(item))")
                Text("\(Localization.t("Created")): \(shortDate(item.createdAt))")
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(height: 50, alignment: .topLeading)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal"), action: reveal)
                IconGlassButton(systemImage: "trash", help: Localization.t("Remove"), role: .destructive, action: remove)
            }
        }
        .padding(AppSpacing.medium)
        .appGlassCard(radius: AppRadius.card, strokeOpacity: isSelected ? 0.18 : 0.08)
        .frame(minHeight: 380, maxHeight: 380)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.32) : Color.clear, lineWidth: 1)
        }
    }
}

private struct LibraryListRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let item: LibraryItem
    let isSelected: Bool
    let toggleSelection: () -> Void
    let reveal: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.medium) {
            Button(action: toggleSelection) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help(Localization.t("Select"))

            FileTypeBadge(FileType.fromBackend(item.fileType))

            PreviewThumbnail(path: item.libraryPath, fileType: item.fileType, height: 64)
                .frame(width: 76)

            VStack(alignment: .leading, spacing: AppSpacing.xsmall) {
                Text(URL(fileURLWithPath: item.libraryPath).lastPathComponent)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.libraryPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(byteText(item.sizeBytes))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .trailing)
            Text(shortDate(item.createdAt))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)

            IconGlassButton(systemImage: "arrow.up.right.square", help: Localization.t("Reveal"), action: reveal)
            IconGlassButton(systemImage: "trash", help: Localization.t("Remove"), role: .destructive, action: remove)
        }
        .padding(AppSpacing.medium)
        .appGlassCard(radius: AppRadius.medium, strokeOpacity: isSelected ? 0.18 : 0.08)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.35) : Color.clear, lineWidth: 1)
        }
    }
}

struct PreviewThumbnail: View {
    @Environment(\.colorScheme) private var colorScheme
    let path: String
    let fileType: String
    var height: CGFloat = 140

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.thumbnailBackground(colorScheme))

            previewContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.border(colorScheme), lineWidth: 1)
        }
    }

    @ViewBuilder private var previewContent: some View {
        let type = FileType.fromBackend(fileType)
        if type.isImage {
            if let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                placeholder(systemName: "exclamationmark.triangle", text: Localization.t("Unable to preview"))
            }
        } else {
            placeholder(systemName: iconName(for: type), text: Localization.t(type.displayName))
        }
    }

    private func placeholder(systemName: String, text: String) -> some View {
        VStack(spacing: AppSpacing.small) {
            Image(systemName: systemName)
                .font(.system(size: min(34, max(24, height * 0.24)), weight: .semibold))
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(.secondary)
        .padding(AppSpacing.medium)
    }

    private func iconName(for type: FileType) -> String {
        switch type {
        case .canvasRaw, .canvasZs: return "checkerboard.rectangle"
        case .ugcTexRaw, .ugcTexZs: return "cube.transparent"
        case .unsupported: return "questionmark.square"
        default: return "photo"
        }
    }
}

@MainActor private func dimensionText(_ item: LibraryItem) -> String {
    if let width = item.width, let height = item.height { return "\(width)x\(height)" }
    return Localization.t("Unknown")
}

@MainActor private func byteText(_ bytes: Int?) -> String {
    guard let bytes else { return Localization.t("Unknown") }
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: Int64(bytes))
}

private func shortDate(_ value: String) -> String {
    value.replacingOccurrences(of: "T", with: " ").split(separator: "+").first.map(String.init) ?? value
}
