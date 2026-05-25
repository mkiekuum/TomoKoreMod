import SwiftUI
import UniformTypeIdentifiers

struct DropZoneView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: ConversionViewModel
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: AppSpacing.medium) {
            Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)

            Text(Localization.t("Drop images, Canvas, UgcTex files or folders here"))
                .font(.headline)
            Text(Localization.t("Folders are scanned recursively. Unsupported files are skipped and logged."))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                viewModel.chooseFiles()
            } label: {
                Label(Localization.t("Choose Files or Folders"), systemImage: "folder.badge.plus")
            }
            .buttonStyle(GlassButtonStyle(prominent: true, tint: .accentColor))
        }
        .frame(maxWidth: .infinity, minHeight: 138)
        .padding(AppSpacing.large)
        .background(isTargeted ? Color.accentColor.opacity(0.10) : AppTheme.recessed(colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.35))
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
            return true
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let droppedURL = item as? URL {
                    url = droppedURL
                } else {
                    url = nil
                }

                if let url {
                    DispatchQueue.main.async {
                        viewModel.addURLs([url])
                    }
                }
            }
        }
    }
}