import AppKit
import Foundation
import SwiftUI

@MainActor
final class ConversionViewModel: ObservableObject {
    @Published var queue: [QueuedFile] = []
    @Published var selectedMode: ConversionMode = .textureToPng
    @Published var outputDirectory: URL = AppSettings.shared.outputDirectory
    @Published var isRunning = false
    @Published var isRepairing = false
    @Published var progress: Double = 0
    @Published var currentFileName = "Idle"
    @Published var successCount = 0
    @Published var failureCount = 0
    @Published var skippedMessages: [String] = []
    @Published var autoImportOutputs = false
    @Published var statusMessage = Localization.t("Ready")
    @Published var showRepairResult = false
    @Published var repairResultMessage = ""

    func applySettings(_ settings: AppSettings) {
        outputDirectory = settings.outputDirectory
        autoImportOutputs = settings.autoImportOutputsToLibrary
        selectedMode = ConversionMode.fromPythonMode(settings.defaultConversionMode)
    }

    var selectedCount: Int { queue.filter(\.isSelected).count }
    var skippedCount: Int { queue.filter { $0.status == .skipped }.count }

    func addURLs(_ urls: [URL]) {
        let discovered = urls.flatMap { scan(url: $0) }
        var existing = Set(queue.map { $0.url.standardizedFileURL.path })
        var added = 0
        for url in discovered {
            let normalized = url.standardizedFileURL
            if existing.contains(normalized.path) { continue }
            existing.insert(normalized.path)
            let ftype = detectFileType(normalized)
            queue.append(QueuedFile(url: normalized, fileType: ftype, isSelected: true))
            added += 1
        }
        if added > 0 {
            statusMessage = String(format: Localization.t("Added items"), added)
            AppLog.append("Added \(added) queue item(s).")
        }
    }

    func clearQueue() {
        queue.removeAll()
        skippedMessages.removeAll()
        progress = 0
        currentFileName = "Idle"
        successCount = 0
        failureCount = 0
        statusMessage = Localization.t("Queue cleared")
        AppLog.append("Queue cleared.")
    }

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputDirectory
        if panel.runModal() == .OK, let url = panel.url {
            outputDirectory = url
            AppLog.append("Output directory set to \(url.path)")
            AppSettings.shared.outputDirectory = url
            Task {
                do {
                    try await AppSettings.shared.save()
                    statusMessage = Localization.t("Output folder saved")
                } catch {
                    statusMessage = Localization.t("Output folder save failed")
                    AppLog.append("Output directory save failed: \(error.localizedDescription)")
                }
            }
        }
    }

    func selectAll() {
        for idx in queue.indices { queue[idx].isSelected = true }
    }

    func deselectAll() {
        for idx in queue.indices { queue[idx].isSelected = false }
    }

    func removeSelected() {
        queue.removeAll { $0.isSelected }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func revealOutputFolder() {
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(outputDirectory)
    }

    func reveal(_ path: String) {
        URL(fileURLWithPath: path).revealInFinder()
    }

    func importQueueToLibrary() async {
        guard !queue.isEmpty else { return }
        statusMessage = Localization.t("Importing queue to library")
        for item in queue {
            do {
                let response = try await PythonBridge.shared.importToLibrary(input: item.url)
                if response.ok {
                    AppLog.append("Imported to library: \(item.url.lastPathComponent)")
                } else {
                    AppLog.append("Library import failed: \(response.error ?? item.url.lastPathComponent)")
                }
            } catch {
                AppLog.append("Library import error: \(error.localizedDescription)")
            }
        }
        statusMessage = Localization.t("Library import finished")
    }

    func startConversion() async {
        guard !queue.isEmpty, !isRunning else { return }
        isRunning = true
        progress = 0
        successCount = 0
        failureCount = 0
        statusMessage = Localization.t("Converting")
        AppLog.append("Starting conversion: \(queue.count) item(s), mode \(selectedMode.rawValue)")

        // process only selected items
        let selectedIndices = queue.indices.filter { queue[$0].isSelected }
        let total = selectedIndices.count
        var processedItems = 0
        for idx in selectedIndices {
            processedItems += 1
            if !isCompatible(fileType: queue[idx].fileType, mode: selectedMode) {
                queue[idx].status = .skipped
                queue[idx].error = nil
                queue[idx].outputPath = nil
                skippedMessages.append("Skipped incompatible file: \(queue[idx].url.lastPathComponent)")
                progress = total > 0 ? Double(processedItems) / Double(total) : 0
                continue
            }

            queue[idx].status = .running
            queue[idx].error = nil
            queue[idx].outputPath = nil
            currentFileName = queue[idx].url.lastPathComponent

            do {
                let batch = try await PythonBridge.shared.convertFile(
                    input: queue[idx].url,
                    outputDirectory: outputDirectory,
                    mode: selectedMode,
                    outputName: nil,
                    level: AppSettings.shared.zstdCompressionLevel
                )
                if let outputs = batch.outputs {
                    // find output corresponding to input
                    if let out = outputs.first(where: { $0.input == queue[idx].url.path }) ?? outputs.first(where: { $0.ok }) {
                        if out.ok {
                            queue[idx].status = .success
                            queue[idx].outputPath = out.output
                            successCount += 1
                            AppLog.append("Converted \(queue[idx].url.lastPathComponent) -> \(out.output ?? "")")
                            if let msg = out.message, msg != "Conversion complete." { AppLog.append(msg) }
                            if autoImportOutputs {
                                for output in outputs where output.ok {
                                    if let outPath = output.output {
                                        _ = try? await PythonBridge.shared.importToLibrary(input: URL(fileURLWithPath: outPath))
                                    }
                                }
                            }
                        } else if out.skipped == true {
                            queue[idx].status = .skipped
                            skippedMessages.append(out.message ?? "Skipped")
                        } else {
                            queue[idx].status = .failed
                            queue[idx].error = out.error ?? "Conversion failed"
                            failureCount += 1
                            AppLog.append("Conversion failed: \(queue[idx].url.lastPathComponent): \(queue[idx].error ?? "unknown")")
                        }
                    } else {
                        queue[idx].status = .failed
                        queue[idx].error = "No output returned"
                        failureCount += 1
                    }
                } else if batch.ok == false {
                    queue[idx].status = .failed
                    queue[idx].error = "Conversion failed"
                    failureCount += 1
                } else {
                    queue[idx].status = .failed
                    queue[idx].error = "Unknown result"
                    failureCount += 1
                }
            } catch {
                queue[idx].status = .failed
                queue[idx].error = error.localizedDescription
                failureCount += 1
                AppLog.append("Conversion error: \(queue[idx].url.lastPathComponent): \(error.localizedDescription)")
            }

            progress = total > 0 ? Double(processedItems) / Double(total) : 0
        }

        currentFileName = "Idle"
        isRunning = false
        statusMessage = String(format: Localization.t("Finished summary"), successCount, failureCount, skippedMessages.count)
        AppLog.append(statusMessage)
    }

    func runDetectionRepair() async {
        guard !isRepairing else { return }
        isRepairing = true
        repairResultMessage = ""
        statusMessage = Localization.t("Detecting and repairing")
        AppLog.append("Detection repair started.")
        defer { isRepairing = false }

        do {
            let installOutput = try await PythonBridge.shared.installOrRepairDependencies()
            if !installOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                AppLog.append("Install/repair output:\n\(installOutput)")
            }

            let response = try await PythonBridge.shared.selfTest()
            if response.ok {
                repairResultMessage = Localization.t("Detection repair succeeded")
                statusMessage = repairResultMessage
                AppLog.append("Detection repair succeeded.")
            } else {
                let message = response.error ?? "Self-test returned ok=false."
                repairResultMessage = Localization.t("Detection repair failed, please check logs")
                statusMessage = repairResultMessage
                AppLog.append("Detection repair self-test failed: \(message)")
            }
        } catch {
            repairResultMessage = Localization.t("Detection repair failed, please check logs")
            statusMessage = repairResultMessage
            AppLog.append("Detection repair failed: \(error.localizedDescription)")
        }

        showRepairResult = true
    }

    private func isCompatible(fileType: FileType, mode: ConversionMode) -> Bool {
        switch mode {
        case .textureToPng:
            return fileType.isTexture
        case .imageToRawPair, .imageToCompressedPair:
            return fileType.isImage
        }
    }

    private func scan(url: URL) -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            skippedMessages.append("Missing: \(url.lastPathComponent)")
            return []
        }

        if isDirectory.boolValue {
            guard let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { return [] }
            return enumerator.compactMap { item in
                guard let fileURL = item as? URL else { return nil }
                if detectFileType(fileURL) != .unsupported {
                    return fileURL
                }
                return nil
            }
        }

        if detectFileType(url) != .unsupported {
            return [url]
        }

        skippedMessages.append("Skipped unsupported file: \(url.lastPathComponent)")
        AppLog.append("Skipped unsupported file: \(url.path)")
        return []
    }
}