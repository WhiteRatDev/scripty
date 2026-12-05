import ScriptableXCore
import SwiftUI
import WidgetKit

struct WidgetsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var settings: SettingsStore

    @State private var selectedScriptID: UUID?
    @State private var size: WidgetSize = .medium
    @State private var spec: WidgetSpec?
    @State private var isRunning = false
    @State private var reloadToken = 0

    private var selectedScript: Script? {
        if let id = selectedScriptID, let script = app.scripts.first(where: { $0.id == id }) {
            return script
        }
        if let id = settings.settings.defaultWidgetScriptID,
           let script = app.scripts.first(where: { $0.id == id }) {
            return script
        }
        return app.scripts.first
    }

    private var defaultScript: Script? {
        guard let id = settings.settings.defaultWidgetScriptID else { return nil }
        return app.scripts.first { $0.id == id }
    }

    private var previewKey: String {
        [
            selectedScript?.id.uuidString ?? "none",
            String(reloadToken),
            String(settings.settings.widgetTimeLimit),
        ].joined(separator: "|")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    if app.scripts.isEmpty {
                        SXEmptyState(
                            icon: "square.grid.2x2",
                            title: "No scripts to render",
                            message: "Create a script that calls Script.setWidget(widget) to see it here.",
                            actionTitle: "Create Script",
                            action: { app.selectedTab = .scripts }
                        )
                        .frame(minHeight: 340)
                    } else {
                        scriptPicker
                        sizePicker
                        previewCard
                        actionRow
                        setupNotes
                    }
                    Color.clear.frame(height: 40)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(SXTheme.background.ignoresSafeArea())
            .navigationTitle("Widgets")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        reloadToken += 1
                        WidgetCenter.shared.reloadAllTimelines()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .disabled(isRunning)
                }
            }
            .task(id: previewKey) {
                await loadPreview()
            }
            .onAppear(perform: selectDefaultIfNeeded)
            .onChange(of: app.scripts) { _ in
                selectDefaultIfNeeded()
            }
        }
    }

    // MARK: - Sections

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(SXTheme.accentSoft)
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(SXTheme.accent)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 4) {
                    Text("JavaScript widgets")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(SXTheme.textPrimary)
                    Text("Build a widget with ListWidget and the stack, text, image and date components.")
                        .font(.system(size: 12))
                        .foregroundColor(SXTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider().overlay(SXTheme.separator)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("DEFAULT SCRIPT")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(SXTheme.textTertiary)
                        .tracking(0.7)
                    Text(defaultScript?.name ?? "Not selected")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(
                            defaultScript == nil ? SXTheme.textTertiary : SXTheme.textPrimary
                        )
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Menu {
                    ForEach(app.scripts) { script in
                        Button {
                            setDefault(script)
                        } label: {
                            if script.id == settings.settings.defaultWidgetScriptID {
                                Label(script.name, systemImage: "checkmark")
                            } else {
                                Text(script.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("Choose")
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundColor(SXTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(SXTheme.accentSoft)
                    .clipShape(Capsule())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .fill(SXTheme.secondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .stroke(SXTheme.separator, lineWidth: 1)
        )
    }

    private var scriptPicker: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeader(title: "Preview Script", subtitle: "Runs in the same sandbox as a home screen widget")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(app.scripts) { script in
                        Button {
                            selectedScriptID = script.id
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: script.isFavorite ? "star.fill" : "curlybraces")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(script.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundColor(
                                script.id == selectedScript?.id ? .white : SXTheme.textSecondary
                            )
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(
                                    script.id == selectedScript?.id
                                        ? SXTheme.accent
                                        : SXTheme.fill
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var sizePicker: some View {
        Picker("Widget size", selection: $size) {
            ForEach(WidgetSize.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PREVIEW")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(SXTheme.textTertiary)
                    .tracking(0.7)
                Spacer()
                if let spec {
                    Text(spec.updatedAt.formatted(date: .omitted, time: .standard))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(SXTheme.textTertiary)
                }
            }

            HStack {
                Spacer(minLength: 0)
                previewSurface
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            if let spec, let message = spec.error {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.error)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SXTheme.errorSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .fill(SXTheme.secondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .stroke(SXTheme.separator, lineWidth: 1)
        )
    }

    private var previewSurface: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(SXTheme.codeBackground)

            if isRunning && spec == nil {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(SXTheme.accent)
                    Text("Running widget script…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(SXTheme.textSecondary)
                }
            } else if let spec {
                WidgetSpecView(spec: spec)
                    .frame(
                        width: size.previewSize.width,
                        height: size.previewSize.height
                    )
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.dashed")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(SXTheme.textTertiary)
                    Text("No preview yet")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                }
            }
        }
        .frame(
            width: size.previewSize.width,
            height: size.previewSize.height
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(
                    spec?.error == nil ? SXTheme.separator : SXTheme.errorSoft,
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .overlay(alignment: .topTrailing) {
            if isRunning {
                ProgressView()
                    .scaleEffect(0.7)
                    .padding(8)
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 9) {
            Button {
                reloadToken += 1
            } label: {
                Label("Run Preview", systemImage: "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(SXTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isRunning || selectedScript == nil)

            Button {
                if let script = selectedScript {
                    setDefault(script)
                }
            } label: {
                Label(
                    selectedScript?.id == settings.settings.defaultWidgetScriptID
                        ? "Default" : "Set Default",
                    systemImage: selectedScript?.id == settings.settings.defaultWidgetScriptID
                        ? "checkmark.circle.fill" : "pin"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(SXTheme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(SXTheme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(selectedScript == nil)

            Button {
                guard let script = selectedScript else { return }
                app.open(script)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(SXTheme.textSecondary)
                    .frame(width: 40, height: 40)
                    .background(SXTheme.fill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(selectedScript == nil)
        }
    }

    private var setupNotes: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Setup", subtitle: "How Scriptable X widgets behave")

            note(
                icon: "hand.tap",
                title: "Add a widget",
                text: "Long-press the Home Screen, tap Edit, then add Scriptable X. Pick small, medium or large."
            )
            note(
                icon: "slider.horizontal.3",
                title: "Per-widget script",
                text: "On iOS 17 or later, long-press a placed widget, choose Edit Widget and pick any script. On iOS 16 the default script above is used."
            )
            note(
                icon: "clock.arrow.circlepath",
                title: "Refresh budget",
                text: "iOS schedules refreshes. Scriptable X asks for one every \(settings.settings.widgetRefreshMinutes) minutes, but WidgetKit may delay it."
            )
            note(
                icon: "lock.shield",
                title: "Sandbox",
                text: "Widget scripts can use network, files, Keychain and device info. UI-only APIs such as the photo picker and permission prompts are blocked."
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .fill(SXTheme.secondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                .stroke(SXTheme.separator, lineWidth: 1)
        )
    }

    private func note(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(SXTheme.accent)
                .frame(width: 26, height: 26)
                .background(SXTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(SXTheme.textPrimary)
                Text(text)
                    .font(.system(size: 11))
                    .foregroundColor(SXTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Actions

    private func selectDefaultIfNeeded() {
        guard selectedScriptID == nil else { return }
        selectedScriptID = settings.settings.defaultWidgetScriptID ?? app.scripts.first?.id
    }

    private func setDefault(_ script: Script) {
        settings.settings.defaultWidgetScriptID = script.id
        selectedScriptID = script.id
        reloadToken += 1
        WidgetCenter.shared.reloadAllTimelines()
        app.showToast("Default widget script: \(script.name)")
    }

    private func loadPreview() async {
        guard let script = selectedScript else {
            spec = nil
            return
        }
        isRunning = true
        defer { isRunning = false }
        let source = (try? app.scriptStore.read(script)) ?? ""
        let result = await WidgetScriptRunner.makeSpec(
            script: script,
            source: source,
            settings: settings.settings,
            mode: .preview
        )
        guard !Task.isCancelled else { return }
        spec = result
    }
}
