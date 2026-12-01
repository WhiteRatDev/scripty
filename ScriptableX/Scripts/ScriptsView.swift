import ScriptableXCore
import SwiftUI
import UniformTypeIdentifiers

struct ScriptsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var settings: SettingsStore

    @State private var searchText = ""
    @State private var filter: ScriptFilter = .all
    @State private var sortOrder: ScriptSortOrder = .modifiedDescending
    @State private var showNewScript = false
    @State private var showNewFolder = false
    @State private var showImporter = false
    @State private var newFolderName = ""
    @State private var scriptToRename: Script?
    @State private var renameText = ""
    @State private var showRename = false
    @State private var scriptToMove: Script?
    @State private var historyScript: Script?
    @State private var shareItem: ShareItem?
    @State private var deleteTarget: Script?

    private var visibleScripts: [Script] {
        let base: [Script]
        switch filter {
        case .all:
            base = app.scripts
        case .favorites:
            base = app.scripts.filter(\.isFavorite)
        case .recent:
            base = app.recentScripts
        }
        let searched: [Script]
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            searched = base
        } else {
            searched = app.scriptStore.search(searchText, in: base)
        }
        return sorted(searched)
    }

    private var sections: [ScriptSection] {
        if filter != .all || !searchText.isEmpty {
            return [ScriptSection(
                title: filter == .recent ? "Recent" : "Results",
                scripts: visibleScripts
            )]
        }
        let grouped = Dictionary(grouping: visibleScripts) { $0.folder }
        var result: [ScriptSection] = []
        if let root = grouped[""], !root.isEmpty {
            result.append(ScriptSection(title: "Scripts", scripts: root))
        }
        for folder in grouped.keys.sorted() where folder != "" {
            result.append(ScriptSection(title: folder, scripts: grouped[folder] ?? []))
        }
        return result.filter { !$0.scripts.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18, pinnedViews: []) {
                    filterBar
                    if visibleScripts.isEmpty {
                        emptyState
                    } else {
                        ForEach(sections, id: \.title) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(section.title.uppercased())
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(SXTheme.textTertiary)
                                        .tracking(0.8)
                                    Spacer()
                                    Text("\(section.scripts.count)")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(SXTheme.textTertiary)
                                }
                                .padding(.horizontal, 4)

                                ForEach(section.scripts) { script in
                                    ScriptRow(
                                        script: script,
                                        onRename: {
                                            scriptToRename = script
                                            renameText = script.name
                                            showRename = true
                                        },
                                        onMove: { scriptToMove = script },
                                        onHistory: { historyScript = script },
                                        onShare: { share(script) },
                                        onDelete: { deleteTarget = script }
                                    )
                                }
                            }
                        }
                    }
                    Color.clear.frame(height: 60)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(SXTheme.background.ignoresSafeArea())
            .navigationTitle("Scripts")
            .searchable(text: $searchText, prompt: "Search scripts and code")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button {
                            showNewScript = true
                        } label: {
                            Label("New Script", systemImage: "plus.square")
                        }
                        Button {
                            newFolderName = ""
                            showNewFolder = true
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                        Divider()
                        Button {
                            showImporter = true
                        } label: {
                            Label("Import Script", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortOrder) {
                            ForEach(ScriptSortOrder.allCases) { order in
                                Text(order.title).tag(order)
                            }
                        }
                        Picker("Filter", selection: $filter) {
                            ForEach(ScriptFilter.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
            .sheet(isPresented: $showNewScript) {
                NewScriptSheet(folders: app.folders) { name, folder in
                    _ = app.create(name: name, folder: folder)
                }
            }
            .sheet(item: $scriptToMove) { script in
                MoveScriptSheet(
                    script: script,
                    folders: app.folders
                ) { folder in
                    app.move(script, to: folder)
                }
            }
            .sheet(item: $historyScript) { script in
                ScriptHistorySheet(script: script)
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("Rename Script", isPresented: $showRename) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    if let script = scriptToRename {
                        app.rename(script, to: renameText)
                    }
                }
            } message: {
                Text("Enter a new name for this script.")
            }
            .alert("New Folder", isPresented: $showNewFolder) {
                TextField("Folder name", text: $newFolderName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    app.createFolder(named: newFolderName)
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [
                    .plainText,
                    .sourceCode,
                    UTType(filenameExtension: "js") ?? .plainText,
                ]
            ) { result in
                switch result {
                case .success(let url):
                    app.importScript(from: url)
                case .failure(let error):
                    app.showToast(error.localizedDescription, isError: true)
                }
            }
            .confirmationDialog(
                "Delete “\(deleteTarget?.name ?? "")”?",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { if !$0 { deleteTarget = nil } }
                ),
                presenting: deleteTarget
            ) { script in
                Button("Delete", role: .destructive) {
                    app.delete(script)
                    deleteTarget = nil
                }
                Button("Cancel", role: .cancel) { deleteTarget = nil }
            } message: { _ in
                Text("This also removes the script's version history. Export it first if you need a copy.")
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ScriptFilter.allCases) { item in
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            filter = item
                        }
                    } label: {
                        Text(item.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(filter == item ? .white : SXTheme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(
                                    filter == item ? SXTheme.accent : SXTheme.fill
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var emptyState: some View {
        SXEmptyState(
            icon: searchText.isEmpty ? "doc.badge.plus" : "magnifyingglass",
            title: searchText.isEmpty ? "No scripts yet" : "Nothing found",
            message: searchText.isEmpty
                ? "Create a JavaScript file and run it with the full Scriptable X API."
                : "Try a different name, tag, folder or piece of code.",
            actionTitle: searchText.isEmpty ? "Create Script" : nil,
            action: searchText.isEmpty ? { showNewScript = true } : nil
        )
        .frame(minHeight: 380)
    }

    private func sorted(_ scripts: [Script]) -> [Script] {
        switch sortOrder {
        case .modifiedDescending:
            return scripts.sorted { $0.modifiedAt > $1.modifiedAt }
        case .modifiedAscending:
            return scripts.sorted { $0.modifiedAt < $1.modifiedAt }
        case .nameAscending:
            return scripts.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .nameDescending:
            return scripts.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending
            }
        case .createdDescending:
            return scripts.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private func share(_ script: Script) {
        do {
            let url = try app.scriptStore.exportURL(for: script)
            shareItem = ShareItem(url: url)
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// One titled group of scripts in the list. A struct is used instead of a
/// tuple because Swift key paths cannot address tuple elements.
struct ScriptSection: Identifiable {
    var id: String { title }
    let title: String
    let scripts: [Script]
}

struct ScriptRow: View {
    @EnvironmentObject private var app: AppModel
    let script: Script
    var onRename: () -> Void
    var onMove: () -> Void
    var onHistory: () -> Void
    var onShare: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(script.isFavorite ? SXTheme.accentSoft : SXTheme.fill)
                Image(systemName: script.isFavorite ? "star.fill" : "curlybraces")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(script.isFavorite ? SXTheme.accent : SXTheme.textSecondary)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(script.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(SXTheme.textPrimary)
                        .lineLimit(1)
                    if script.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundColor(SXTheme.accent)
                    }
                }
                HStack(spacing: 6) {
                    Text(script.displayFolder)
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.textTertiary)
                    Text("•")
                        .foregroundColor(SXTheme.textTertiary)
                    Text(script.modifiedAt, style: .relative)
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.textTertiary)
                }
            }

            Spacer(minLength: 4)

            Button {
                app.run(script)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(SXTheme.success)
                    .frame(width: 32, height: 32)
                    .background(SXTheme.successSoft)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Menu {
                Button { app.open(script) } label: {
                    Label("Open", systemImage: "square.and.pencil")
                }
                Button { app.run(script) } label: {
                    Label("Run", systemImage: "play.fill")
                }
                Divider()
                Button {
                    app.toggleFavorite(script)
                } label: {
                    Label(
                        script.isFavorite ? "Remove Favorite" : "Favorite",
                        systemImage: script.isFavorite ? "star.slash" : "star"
                    )
                }
                Button(action: onRename) {
                    Label("Rename", systemImage: "pencil")
                }
                Button {
                    app.duplicate(script)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                Button(action: onMove) {
                    Label("Move to Folder", systemImage: "folder")
                }
                Button(action: onHistory) {
                    Label("Version History", systemImage: "clock.arrow.circlepath")
                }
                Button(action: onShare) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(SXTheme.textTertiary)
                    .frame(width: 28, height: 32)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(SXTheme.secondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(SXTheme.separator, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            app.open(script)
        }
    }
}

struct NewScriptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let folders: [String]
    let onCreate: (String, String) -> Void

    @State private var name = ""
    @State private var folder = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Script name", text: $name)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Name")
                }
                Section {
                    Picker("Folder", selection: $folder) {
                        Text("Root").tag("")
                        ForEach(folders, id: \.self) { item in
                            Text(item).tag(item)
                        }
                    }
                } header: {
                    Text("Location")
                }
            }
            .scrollContentBackground(.hidden)
            .background(SXTheme.background)
            .navigationTitle("New Script")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(name, folder)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct MoveScriptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let script: Script
    let folders: [String]
    let onMove: (String) -> Void

    var body: some View {
        NavigationStack {
            List {
                Button {
                    onMove("")
                    dismiss()
                } label: {
                    HStack {
                        Label("Root", systemImage: "folder")
                        Spacer()
                        if script.folder.isEmpty {
                            Image(systemName: "checkmark")
                                .foregroundColor(SXTheme.accent)
                        }
                    }
                }
                ForEach(folders, id: \.self) { folder in
                    Button {
                        onMove(folder)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder, systemImage: "folder.fill")
                            Spacer()
                            if script.folder == folder {
                                Image(systemName: "checkmark")
                                    .foregroundColor(SXTheme.accent)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SXTheme.background)
            .navigationTitle("Move “\(script.name)”")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ScriptHistorySheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    let script: Script

    @State private var versions: [ScriptVersion] = []

    var body: some View {
        NavigationStack {
            Group {
                if versions.isEmpty {
                    SXEmptyState(
                        icon: "clock.arrow.circlepath",
                        title: "No versions yet",
                        message: "Every save keeps the previous content here, up to 30 versions."
                    )
                } else {
                    List(versions) { version in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(version.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(SXTheme.textPrimary)
                                Spacer()
                                Text("\(version.byteCount) B")
                                    .font(.system(size: 10))
                                    .foregroundColor(SXTheme.textTertiary)
                            }
                            Text(version.content.prefix(180))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(SXTheme.textSecondary)
                                .lineLimit(3)
                            Button("Restore") {
                                app.open(script)
                                app.editor.restore(version)
                                dismiss()
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(SXTheme.accent)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(SXTheme.secondaryBackground)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(SXTheme.background)
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                versions = app.scriptStore.history(for: script)
            }
        }
    }
}
