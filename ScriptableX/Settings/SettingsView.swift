import ScriptableXCore
import SwiftUI
import UIKit
import WidgetKit

struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var settings: SettingsStore

    @State private var showKeychainConfirm = false
    @State private var showResetConfirm = false
    @State private var shareItem: ShareItem?

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                editorSection
                executionSection
                widgetSection
                securitySection
                historySection
                aboutSection
                resetSection
            }
            .scrollContentBackground(.hidden)
            .background(SXTheme.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .tint(SXTheme.accent)
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .onChange(of: settings.settings.defaultWidgetScriptID) { _ in
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: $settings.settings.appearance) {
                ForEach(AppSettings.Appearance.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("Accent", systemImage: "paintpalette")
                Spacer()
                HStack(spacing: 6) {
                    ForEach(accentSwatches, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 15, height: 15)
                    }
                }
            }
            .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("Appearance", subtitle: "Dark-first, with a light mode when you want it")
        }
    }

    private var accentSwatches: [UInt32] {
        [0x8B7CFF, 0x50D890, 0xFF5C70, 0xFFC65C, 0x6FB3FF]
    }

    // MARK: - Editor

    private var editorSection: some View {
        Section {
            Stepper(value: $settings.settings.editorFontSize, in: 10...28, step: 1) {
                HStack {
                    Text("Font Size")
                    Spacer()
                    Text("\(Int(settings.settings.editorFontSize)) pt")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(SXTheme.textSecondary)
                }
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Picker("Tab Width", selection: $settings.settings.editorTabWidth) {
                ForEach([2, 3, 4, 8], id: \.self) { width in
                    Text("\(width) spaces").tag(width)
                }
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Toggle("Line Wrapping", isOn: $settings.settings.editorLineWrapping)
                .listRowBackground(SXTheme.secondaryBackground)
            Toggle("Show Line Numbers", isOn: $settings.settings.editorShowLineNumbers)
                .listRowBackground(SXTheme.secondaryBackground)
            Toggle(
                "Show Invisible Characters",
                isOn: $settings.settings.editorShowInvisibleCharacters
            )
            .listRowBackground(SXTheme.secondaryBackground)

            Toggle("Autosave", isOn: $settings.settings.autoSave)
                .listRowBackground(SXTheme.secondaryBackground)

            if settings.settings.autoSave {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Autosave Delay")
                        Spacer()
                        Text(String(format: "%.1f s", settings.settings.autoSaveDelay))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(SXTheme.textSecondary)
                    }
                    Slider(
                        value: $settings.settings.autoSaveDelay,
                        in: 0.5...5,
                        step: 0.5
                    )
                    .tint(SXTheme.accent)
                }
                .listRowBackground(SXTheme.secondaryBackground)
            }
        } header: {
            sectionHeader("Editor", subtitle: "Runestone with tree-sitter JavaScript highlighting")
        }
    }

    // MARK: - Execution

    private var executionSection: some View {
        Section {
            Stepper(
                value: $settings.settings.scriptTimeLimit,
                in: 5...300,
                step: 5
            ) {
                settingRow(
                    "Script Time Limit",
                    value: "\(Int(settings.settings.scriptTimeLimit)) s"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Stepper(
                value: $settings.settings.requestTimeout,
                in: 5...120,
                step: 5
            ) {
                settingRow(
                    "Request Timeout",
                    value: "\(Int(settings.settings.requestTimeout)) s"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Toggle("Allow Network Requests", isOn: $settings.settings.allowNetwork)
                .listRowBackground(SXTheme.secondaryBackground)

            Text("Time limits are cooperative. A synchronous infinite loop cannot be interrupted by JavaScriptCore, so Scriptable X discards that VM and reports a timeout.")
                .font(.system(size: 11))
                .foregroundColor(SXTheme.textSecondary)
                .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("Execution", subtitle: "Limits protect the app from runaway scripts")
        }
    }

    // MARK: - Widgets

    private var widgetSection: some View {
        Section {
            Picker(
                "Default Widget Script",
                selection: Binding<UUID?>(
                    get: { settings.settings.defaultWidgetScriptID },
                    set: { settings.settings.defaultWidgetScriptID = $0 }
                )
            ) {
                Text("None").tag(Optional<UUID>.none)
                ForEach(app.scripts) { script in
                    Text(script.name).tag(Optional(script.id))
                }
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Stepper(
                value: $settings.settings.widgetRefreshMinutes,
                in: 15...240,
                step: 15
            ) {
                settingRow(
                    "Refresh Interval",
                    value: "\(settings.settings.widgetRefreshMinutes) min"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Stepper(
                value: $settings.settings.widgetTimeLimit,
                in: 5...60,
                step: 5
            ) {
                settingRow(
                    "Widget Time Limit",
                    value: "\(Int(settings.settings.widgetTimeLimit)) s"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Text("iOS treats the refresh interval as a request. WidgetKit decides the final schedule based on battery and usage. Per-widget script selection needs iOS 17 or later.")
                .font(.system(size: 11))
                .foregroundColor(SXTheme.textSecondary)
                .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("Widgets", subtitle: "Timelines, refresh and the default script")
        }
    }

    // MARK: - Security

    private var securitySection: some View {
        Section {
            Toggle(
                "Confirm External Run Links",
                isOn: $settings.settings.confirmExternalRuns
            )
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("App Group", systemImage: "square.stack.3d.up")
                Spacer()
                Text(AppGroup.isSharedContainerAvailable ? "Shared" : "Local fallback")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(
                        AppGroup.isSharedContainerAvailable
                            ? SXTheme.success
                            : SXTheme.warning
                    )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("Script Secrets", systemImage: "key.fill")
                Spacer()
                Text("\(app.scripts.count) namespaces")
                    .font(.system(size: 12))
                    .foregroundColor(SXTheme.textSecondary)
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Button(role: .destructive) {
                showKeychainConfirm = true
            } label: {
                Label("Remove All Keychain Secrets", systemImage: "key.slash")
            }
            .listRowBackground(SXTheme.secondaryBackground)
            .confirmationDialog(
                "Remove every script's Keychain secrets?",
                isPresented: $showKeychainConfirm,
                titleVisibility: .visible
            ) {
                Button("Remove Secrets", role: .destructive) {
                    removeAllSecrets()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Scripts will have to ask for API keys and passwords again.")
            }

            Text("Scripts can only read and write inside the shared Documents folder. Absolute paths and “..” traversal are rejected. Secrets use per-script Keychain namespaces.")
                .font(.system(size: 11))
                .foregroundColor(SXTheme.textSecondary)
                .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("Security", subtitle: "Sandboxing, secrets and external links")
        }
    }

    // MARK: - History

    private var historySection: some View {
        Section {
            Toggle("Keep Version History", isOn: $settings.settings.historyEnabled)
                .listRowBackground(SXTheme.secondaryBackground)

            Stepper(
                value: $settings.settings.historyLimit,
                in: 5...100,
                step: 5
            ) {
                settingRow(
                    "Versions Per Script",
                    value: "\(settings.settings.historyLimit)"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Stepper(
                value: $settings.settings.consoleRetentionLimit,
                in: 100...5000,
                step: 100
            ) {
                settingRow(
                    "Console Entries",
                    value: "\(settings.settings.consoleRetentionLimit)"
                )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Button {
                app.consoleStore.clear()
                app.showToast("Console cleared")
            } label: {
                Label("Clear Console History", systemImage: "trash")
            }
            .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("History", subtitle: "Version snapshots and console retention")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            HStack {
                Label("Version", systemImage: "app.badge")
                Spacer()
                Text(AppInfo.versionDescription)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(SXTheme.textSecondary)
            }
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("Device", systemImage: "iphone")
                Spacer()
                Text("\(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)")
                    .font(.system(size: 12))
                    .foregroundColor(SXTheme.textSecondary)
            }
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("Scripts", systemImage: "doc.text")
                Spacer()
                Text("\(app.scripts.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(SXTheme.textSecondary)
            }
            .listRowBackground(SXTheme.secondaryBackground)

            HStack {
                Label("Shared Storage", systemImage: "externaldrive.badge.icloud")
                Spacer()
                Text(AppGroup.isSharedContainerAvailable ? "Available" : "Unavailable")
                    .font(.system(size: 12))
                    .foregroundColor(
                        AppGroup.isSharedContainerAvailable
                            ? SXTheme.success
                            : SXTheme.error
                    )
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Button {
                copyDiagnostics()
            } label: {
                Label("Copy Diagnostics", systemImage: "doc.on.doc")
            }
            .listRowBackground(SXTheme.secondaryBackground)

            Button {
                shareDiagnostics()
            } label: {
                Label("Share Diagnostics", systemImage: "square.and.arrow.up")
            }
            .listRowBackground(SXTheme.secondaryBackground)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 7) {
                    Text("scriptablex://run?name=Hello%20World")
                    Text("scriptablex://open?name=Hello%20World")
                    Text("scriptablex://create?name=New%20Script&folder=Examples")
                    Text("scriptablex://run?name=Hello%20World&text=From%20Shortcuts")
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(SXTheme.textSecondary)
                .textSelection(.enabled)
                .padding(.vertical, 4)
            } label: {
                Label("URL Scheme", systemImage: "link")
            }
            .listRowBackground(SXTheme.secondaryBackground)

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    limitation(
                        "Synchronous loops",
                        "JavaScriptCore has no public interruption API. A blocking loop can only be abandoned; the runtime is isolated and replaced."
                    )
                    limitation(
                        "Widget refresh",
                        "WidgetKit controls the refresh budget and may show older timelines."
                    )
                    limitation(
                        "Widget configuration",
                        "Choosing a different script per placed widget requires iOS 17. iOS 16 uses the default script."
                    )
                    limitation(
                        "Photos and permissions",
                        "Widget scripts cannot present pickers or permission prompts."
                    )
                }
                .padding(.vertical, 4)
            } label: {
                Label("Known Limitations", systemImage: "exclamationmark.triangle")
            }
            .listRowBackground(SXTheme.secondaryBackground)
        } header: {
            sectionHeader("About", subtitle: "Diagnostics and platform behavior")
        }
    }

    // MARK: - Reset

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                showResetConfirm = true
            } label: {
                Label("Reset All Settings", systemImage: "arrow.counterclockwise")
            }
            .listRowBackground(SXTheme.secondaryBackground)
            .confirmationDialog(
                "Reset every setting?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Settings", role: .destructive) {
                    settings.reset()
                    app.showToast("Settings reset")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Scripts, history and Keychain secrets are kept.")
            }

            HStack {
                Spacer()
                VStack(spacing: 4) {
                    Text("Scriptable X")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                    Text("JavaScript, natively on iOS")
                        .font(.system(size: 10))
                        .foregroundColor(SXTheme.textTertiary)
                }
                Spacer()
            }
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(SXTheme.textTertiary)
                .tracking(0.8)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(SXTheme.textSecondary)
                .textCase(nil)
        }
    }

    private func settingRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(SXTheme.textSecondary)
        }
    }

    private func limitation(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(SXTheme.textPrimary)
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(SXTheme.textSecondary)
        }
    }

    private func removeAllSecrets() {
        for script in app.scripts {
            KeychainStore(
                service: "com.scriptablex.scripts.\(script.id.uuidString)"
            ).removeAll()
        }
        app.showToast("Keychain secrets removed")
    }

    private func diagnostics() -> String {
        var lines: [String] = []
        lines.append("Scriptable X diagnostics")
        lines.append("Version: \(AppInfo.versionDescription)")
        lines.append("Device: \(UIDevice.current.model)")
        lines.append("System: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        lines.append("Bundle: \(AppInfo.bundleIdentifier)")
        lines.append("App Group: \(AppGroup.containerURL.path)")
        lines.append("App Group shared: \(AppGroup.isSharedContainerAvailable)")
        lines.append("Scripts: \(app.scripts.count)")
        lines.append("Folders: \(app.folders.count)")
        lines.append("Console entries: \(app.consoleStore.entries.count)")
        lines.append("Runs: \(app.consoleStore.runs.count)")
        lines.append("Appearance: \(settings.settings.appearance.title)")
        lines.append("Widget refresh: \(settings.settings.widgetRefreshMinutes) min")
        return lines.joined(separator: "\n")
    }

    private func copyDiagnostics() {
        UIPasteboard.general.string = diagnostics()
        app.showToast("Diagnostics copied")
    }

    private func shareDiagnostics() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptableX-Diagnostics.txt")
        do {
            try diagnostics().write(to: url, atomically: true, encoding: .utf8)
            shareItem = ShareItem(url: url)
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}
