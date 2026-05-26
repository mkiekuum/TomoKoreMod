import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var language: String = "zh"
    @Published var theme: String = "light" {
        didSet { applyAppearance() }
    }
    @Published var outputDirectory: URL = AppSettings.desktopDirectory
    @Published var autoImportOutputsToLibrary: Bool = false
    @Published var defaultConversionMode: String = "png_to_compressed_pair"
    @Published var rememberLastInputFolder: Bool = true
    @Published var lastInputFolder: String = ""
    @Published var libraryViewMode: String = "grid"
    @Published var confirmBeforeRemove: Bool = true
    @Published var zstdCompressionLevel: Int = 19

    private init() {
        loadSynchronouslyFromDisk()
        applyAppearance()
    }

    func applyAppearance() {
        NSApp.appearance = NSAppearance(named: normalizedTheme(theme) == "dark" ? .darkAqua : .aqua)
    }

    static var desktopDirectory: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop", isDirectory: true)
    }

    private func normalizedTheme(_ value: String) -> String {
        value == "dark" ? "dark" : "light"
    }

    private func normalizedLanguage(_ value: String) -> String {
        value == "en" ? "en" : "zh"
    }

    private func resolvedOutputDirectory(_ value: String) -> URL {
        value == "DESKTOP" ? Self.desktopDirectory : URL(fileURLWithPath: value)
    }

    private func outputDirectoryPayloadValue() -> String {
        outputDirectory.standardizedFileURL.path == Self.desktopDirectory.standardizedFileURL.path
            ? "DESKTOP"
            : outputDirectory.path
    }

    private func settingsFileURL() -> URL {
        PythonBridge.shared.dataDirectory.appendingPathComponent("settings.json")
    }

    private func applySettingsDictionary(_ dict: [String: Any]) {
        if let lang = dict["language"] as? String { self.language = normalizedLanguage(lang) }
        if let theme = dict["theme"] as? String { self.theme = normalizedTheme(theme) }
        if let out = dict["outputDirectory"] as? String { self.outputDirectory = resolvedOutputDirectory(out) }
        if let autoImp = dict["autoImportOutputsToLibrary"] as? Bool { self.autoImportOutputsToLibrary = autoImp }
        if let def = dict["defaultConversionMode"] as? String { self.defaultConversionMode = def }
        if let remember = dict["rememberLastInputFolder"] as? Bool { self.rememberLastInputFolder = remember }
        if let last = dict["lastInputFolder"] as? String { self.lastInputFolder = last }
        if let lib = dict["libraryViewMode"] as? String { self.libraryViewMode = lib }
        if let confirm = dict["confirmBeforeRemove"] as? Bool { self.confirmBeforeRemove = confirm }
        if let level = dict["zstdCompressionLevel"] as? Int { self.zstdCompressionLevel = min(max(level, 1), 22) }
    }

    private func loadSynchronouslyFromDisk() {
        guard let data = try? Data(contentsOf: settingsFileURL()),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any]
        else { return }
        applySettingsDictionary(dict)
    }

    func load() async {
        do {
            let dict = try await PythonBridge.shared.getSettings()
            applySettingsDictionary(dict)
        } catch {
            LaunchLog.append("errors during initialization: failed to load settings: \(error.localizedDescription)")
            AppLog.append("Failed to load settings: \(error.localizedDescription)")
        }
        applyAppearance()
    }

    func save() async throws {
        var payload: [String: Any] = [:]
        language = normalizedLanguage(language)
        payload["language"] = language
        theme = normalizedTheme(theme)
        payload["theme"] = theme
        payload["outputDirectory"] = outputDirectoryPayloadValue()
        payload["autoImportOutputsToLibrary"] = autoImportOutputsToLibrary
        payload["defaultConversionMode"] = defaultConversionMode
        payload["rememberLastInputFolder"] = rememberLastInputFolder
        payload["lastInputFolder"] = lastInputFolder
        payload["libraryViewMode"] = libraryViewMode
        payload["confirmBeforeRemove"] = confirmBeforeRemove
        payload["zstdCompressionLevel"] = zstdCompressionLevel

        _ = try await PythonBridge.shared.saveSettings(settings: payload)
        applyAppearance()
        AppLog.append("Settings saved.")
    }
}
