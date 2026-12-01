import Foundation
import ScriptableXCore
import SwiftUI

struct EditorView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var editor: EditorModel
    @EnvironmentObject private var runner: ScriptRunner

    @State private var showHistory = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var shareItem: ShareItem?
    @State private var showShare = false
    @State private var showErrorDetails = false

    var body: some View {
        NavigationStack {
            Group {
                if let script = editor.currentScript {
                    editorContent(script: script)
                } else {
                    emptyState
                }
            }
            .background(SXTheme.background.ignoresSafeArea())
            .navigationTitle(editor.currentScript?.name ?? "Editor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showHistory) {
                if let script = editor.currentScript {
                    ScriptHistorySheet(script: script)
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("Rename Script", isPresented: $showRename) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    _ = editor.rename(to: renameText)
                }
            } message: {
                Text("The file keeps its contents and version history.")
            }
        }
    }

    // MARK: - Content

    private func editorContent(script: Script) -> some View {
        VStack(spacing: 0) {
            statusBar(script: script)
            Divider().overlay(SXTheme.separator)
            CodeEditorView(
                bridge: editor.bridge,
                text: editor.text,
                documentID: editor.documentID,
                settings: settings.settings
            ) { value in
                editor.textChanged(value)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(SXTheme.codeBackground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            accessoryBar
        }
    }

    private func statusBar(script: Script) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(editor.isDirty ? SXTheme.warning : SXTheme.success)
                    .frame(width: 7, height: 7)
                Text(editor.isDirty ? "Unsaved changes" : "Saved")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(editor.isDirty ? SXTheme.warning : SXTheme.textSecondary)

                Spacer(minLength: 8)

                if editor.isRunning {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.6)
                        Text("Running")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(SXTheme.accent)
                    }
                } else if let result = editor.lastResult {
                    HStack(spacing: 5) {
                        Image(systemName: result.outcome.symbolName)
                            .font(.system(size: 10, weight: .semibold))
                        Text(result.outcome.title)
                            .font(.system(size: 11, weight: .semibold))
                        Text(String(format: "%.0f ms", result.duration * 1000))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(SXTheme.textTertiary)
                    }
                    .foregroundColor(color(for: result.outcome))
                } else {
                    Text(script.displayFolder)
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.textTertiary)
                }
            }

            if let result = editor.lastResult, let error = result.error {
                Button {
                    showErrorDetails = true
                } label: {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "xmark.octagon.fill")
                            .font(.system(size: 11))
                            .foregroundColor(SXTheme.error)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(error.displayTitle)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(SXTheme.error)
                            Text(error.message)
                                .font(.system(size: 11))
                                .foregroundColor(SXTheme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        if let line = error.line {
                            Text("Line \(line)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(SXTheme.textTertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(SXTheme.errorSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let spec = editor.lastResult?.widgetSpec, spec.error == nil {
                Button {
                    app.selectedTab = .widgets
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 10))
                        Text("Widget rendered — preview it")
                            .font(.system(size: 11, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(SXTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(SXTheme.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(SXTheme.secondaryBackground)
        .alert("Script Error", isPresented: $showErrorDetails) {
            Button("OK", role: .cancel) {}
        } message: {
            if let error = editor.lastResult?.error {
                Text(detailText(error))
            }
        }
    }

    private func detailText(_ error: ScriptError) -> String {
        var lines = ["\(error.displayTitle): \(error.message)"]
        if let line = error.line {
            lines.append("Line: \(line)")
        }
        if let stack = error.stack, !stack.isEmpty {
            lines.append("")
            lines.append(stack)
        }
        return lines.joined(separator: "\n")
    }

    private func color(for outcome: RunOutcome) -> Color {
        switch outcome {
        case .success: return SXTheme.success
        case .failure: return SXTheme.error
        case .stopped: return SXTheme.warning
        case .timedOut: return SXTheme.warning
        }
    }

    // MARK: - Accessory bar

    private var accessoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                snippetButton("Tab") {
                    editor.bridge.insert(
                        String(repeating: " ", count: max(2, settings.settings.editorTabWidth))
                    )
                }
                snippetButton("()") { editor.bridge.insert("()") }
                snippetButton("{}") { editor.bridge.insert("{}") }
                snippetButton("[]") { editor.bridge.insert("[]") }
                snippetButton("\"\"") { editor.bridge.insert("\"\"") }
                snippetButton("''") { editor.bridge.insert("''") }
                snippetButton("``") { editor.bridge.insert("``") }
                snippetButton("=>") { editor.bridge.insert(" => ") }
                snippetButton(";") { editor.bridge.insert(";") }
                snippetButton("log") { editor.bridge.insert("console.log()") }
                snippetButton("if") { editor.bridge.insert("if () {\n  \n}") }
                snippetButton("for") {
                    editor.bridge.insert("for (let i = 0; i < ; i++) {\n  \n}")
                }
                snippetButton("await") { editor.bridge.insert("await ") }
                snippetButton("try") {
                    editor.bridge.insert("try {\n  \n} catch (error) {\n  console.error(error);\n}")
                }

                Divider()
                    .frame(height: 18)

                Button {
                    editor.bridge.dismissKeyboard()
                } label: {
                    Label("Done", systemImage: "keyboard.chevron.compact.down")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                        .frame(width: 34, height: 30)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 42)
        .background(
            SXTheme.elevatedBackground
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(SXTheme.separator)
                        .frame(height: 1)
                }
        )
    }

    private func snippetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(SXTheme.textPrimary)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(SXTheme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Menu {
                if editor.currentScript != nil {
                    Button {
                        renameText = editor.currentScript?.name ?? ""
                        showRename = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button {
                        showHistory = true
                    } label: {
                        Label("Version History", systemImage: "clock.arrow.circlepath")
                    }
                    Button {
                        if let script = editor.currentScript {
                            app.duplicate(script)
                        }
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    Divider()
                    Button {
                        editor.format()
                    } label: {
                        Label("Format", systemImage: "text.alignleft")
                    }
                    Button {
                        editor.bridge.presentFind()
                    } label: {
                        Label("Find and Replace", systemImage: "magnifyingglass")
                    }
                    Divider()
                    Button {
                        share()
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        editor.close()
                        app.selectedTab = .scripts
                    } label: {
                        Label("Close Script", systemImage: "xmark.square")
                    }
                } else {
                    Button {
                        app.selectedTab = .scripts
                    } label: {
                        Label("Browse Scripts", systemImage: "doc.text")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16, weight: .semibold))
            }
        }

        ToolbarItemGroup(placement: .navigationBarTrailing) {
            if editor.currentScript != nil {
                Button {
                    if editor.isDirty {
                        _ = editor.save()
                    }
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(editor.isDirty ? SXTheme.textPrimary : SXTheme.textTertiary)
                }
                .disabled(!editor.isDirty)

                Button {
                    if runner.state.isRunning {
                        editor.stop()
                    } else {
                        editor.run()
                    }
                } label: {
                    Image(systemName: runner.state.isRunning ? "stop.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(runner.state.isRunning ? SXTheme.error : SXTheme.success)
                }
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 18) {
                SXEmptyState(
                    icon: "chevron.left.forwardslash.chevron.right",
                    title: "Nothing open",
                    message: "Pick a script from the library or create a new one to start coding.",
                    actionTitle: "Browse Scripts",
                    action: { app.selectedTab = .scripts }
                )
                .frame(minHeight: 320)

                if !app.recentScripts.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Recent", subtitle: "Jump back into your last scripts")
                        ForEach(app.recentScripts.prefix(6)) { script in
                            Button {
                                app.open(script)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "curlybraces")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(SXTheme.accent)
                                        .frame(width: 30, height: 30)
                                        .background(SXTheme.accentSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(script.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(SXTheme.textPrimary)
                                        Text(script.displayFolder)
                                            .font(.system(size: 11))
                                            .foregroundColor(SXTheme.textTertiary)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(SXTheme.textTertiary)
                                }
                                .padding(10)
                                .background(SXTheme.secondaryBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func share() {
        guard let url = editor.shareURL() else {
            app.showToast("Open a saved script before sharing.", isError: true)
            return
        }
        shareItem = ShareItem(url: url)
    }
}
