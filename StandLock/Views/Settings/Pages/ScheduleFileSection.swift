import AppKit
import SwiftUI
import UniformTypeIdentifiers
import StandLockCore

/// Native file panels and confirmation for schedule-only transfers.
struct ScheduleFileSection: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var languageStore: LanguageStore
    @State private var prompt: Prompt?
    @State private var exportSelection: ExportSelection?
    @State private var pendingExport: [Schedule]?

    private struct ExportSelection: Identifiable {
        let id = UUID()
        let schedules: [Schedule]
    }

    private enum Prompt {
        case confirm(ScheduleExport, message: String)
        case importFailed(message: String)
        case exportFailed(message: String)

        var title: LocalizedStringKey {
            switch self {
            case .confirm: "Import Schedules?"
            case .importFailed: "Could Not Import Schedules"
            case .exportFailed: "Could Not Export Schedules"
            }
        }

        var message: String {
            switch self {
            case .confirm(_, let message), .importFailed(let message), .exportFailed(let message): message
            }
        }
    }

    var body: some View {
        SettingsSection("Schedule Files") {
            SettingsRow("Export Schedules", symbol: "arrow.up.doc", description: "Choose schedules to save to a file") {
                Button("Export…", action: chooseExport)
                    .disabled(coordinator.schedules.isEmpty)
            }
            SettingsRowDivider()
            SettingsRow("Import Schedules", symbol: "arrow.down.doc", description: "Add schedules from a file and update matching schedules") {
                Button("Import…", action: chooseImport)
            }
        }
        .sheet(item: $exportSelection, onDismiss: exportSelectionDismissed) { selection in
            LocalizedRoot(store: languageStore) {
                ScheduleExportSelectionView(
                    schedules: selection.schedules,
                    onCancel: { exportSelection = nil },
                    onExport: { selected in
                        pendingExport = selected
                        exportSelection = nil
                    }
                )
            }
        }
        .alert(
            Text(prompt?.title ?? "Import Schedules?"),
            isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } }),
            presenting: prompt
        ) { prompt in
            switch prompt {
            case .confirm(let file, _):
                Button("Import") { apply(file) }
                Button("Cancel", role: .cancel) {}
            case .importFailed, .exportFailed:
                Button("OK") {}
            }
        } message: { prompt in
            Text(verbatim: prompt.message)
        }
    }

    private var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.delegate is SettingsWindowDelegate }
    }

    private func chooseExport() {
        pendingExport = nil
        exportSelection = ExportSelection(schedules: coordinator.schedules)
    }

    /// Attach the save panel only after the selection sheet has fully detached.
    private func exportSelectionDismissed() {
        guard let selected = pendingExport else { return }
        pendingExport = nil
        export(selected)
    }

    private func export(_ schedules: [Schedule]) {
        guard !schedules.isEmpty, let window = settingsWindow else { return }
        let data: Data
        do {
            data = try ScheduleExport(schedules: schedules).encoded()
        } catch {
            prompt = .exportFailed(message: error.localizedDescription)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = languageStore.string("standlock - block timer Schedules") + ".json"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                show(.exportFailed(message: error.localizedDescription))
            }
        }
    }

    private func chooseImport() {
        guard let window = settingsWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { show(await read(url)) }
        }
    }

    /// Waits for the panel's sheet to detach before presenting the alert.
    private func show(_ next: Prompt) {
        DispatchQueue.main.async { prompt = next }
    }

    private func read(_ url: URL) async -> Prompt {
        do {
            let file = try await Task.detached(priority: .userInitiated) {
                try ScheduleFileReader.read(from: url)
            }.value
            let summary = try ScheduleImport(current: coordinator.schedules, imported: file.schedules)
            return .confirm(file, message: message(for: summary))
        } catch let error as ScheduleImportError {
            return .importFailed(message: message(for: error))
        } catch {
            return .importFailed(message: message(for: .unreadable))
        }
    }

    private func apply(_ file: ScheduleExport) {
        guard case .success = coordinator.importSchedules(file.schedules) else {
            show(.importFailed(message: languageStore.string("Unlock protected schedules before importing a file that changes or removes them.")))
            return
        }
    }

    private func message(for error: ScheduleImportError) -> String {
        switch error {
        case .notScheduleFile:
            languageStore.string("This file is not a standlock - block timer schedules file.")
        case .newerVersion:
            languageStore.string("This file was made by a newer version of standlock - block timer. Update standlock - block timer to import it.")
        case .unreadable:
            languageStore.string("This file could not be read. It may be damaged or made by a newer version of standlock - block timer.")
        }
    }

    private func message(for summary: ScheduleImport) -> String {
        guard !summary.isEmpty else { return languageStore.string("No schedules need to be added or updated.") }
        let formatter = ListFormatter()
        formatter.locale = languageStore.locale
        func list(_ names: [String]) -> String { formatter.string(from: names) ?? names.joined(separator: ", ") }
        var lines: [String] = []
        if !summary.addedSchedules.isEmpty { lines.append(languageStore.string("Adds schedules: \(list(summary.addedSchedules))")) }
        if !summary.changedSchedules.isEmpty { lines.append(languageStore.string("Changes schedules: \(list(summary.changedSchedules))")) }
        lines.append(languageStore.string("Your other schedules and app settings will be kept."))
        return lines.joined(separator: "\n")
    }
}
