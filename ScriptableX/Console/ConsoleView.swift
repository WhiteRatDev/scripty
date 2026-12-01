import ScriptableXCore
import SwiftUI
import UIKit

private enum ConsoleMode: String, CaseIterable, Identifiable {
    case logs
    case runs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .logs: return "Logs"
        case .runs: return "Runs"
        }
    }
}

struct ConsoleView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var console: ConsoleStore

    @State private var mode: ConsoleMode = .logs
    @State private var selectedLevel: LogLevel?
    @State private var searchText = ""
    @State private var showClearConfirm = false
    @State private var shareItem: ShareItem?

    private var logs: [LogEntry] {
        console.filtered(level: selectedLevel, query: searchText)
    }

    private var runs: [RunRecord] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return console.runs }
        let needle = trimmed.lowercased()
        return console.runs.filter {
            $0.scriptName.lowercased().contains(needle)
                || ($0.errorMessage ?? "").lowercased().contains(needle)
                || ($0.output ?? "").lowercased().contains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider().overlay(SXTheme.separator)
                content
            }
            .background(SXTheme.background.ignoresSafeArea())
            .navigationTitle("Console")
            .searchable(text: $searchText, prompt: "Search logs and runs")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            exportLogs()
                        } label: {
                            Label("Share Logs", systemImage: "square.and.arrow.up")
                        }
                        .disabled(console.entries.isEmpty)
                        Divider()
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Label("Clear Console", systemImage: "trash")
                        }
                        .disabled(console.entries.isEmpty && console.runs.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .confirmationDialog(
                "Clear console history?",
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear Logs", role: .destructive) {
                    console.clearLogs()
                }
                Button("Clear Logs and Runs", role: .destructive) {
                    console.clear()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone. Scripts are not affected.")
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Picker("Mode", selection: $mode) {
                    ForEach(ConsoleMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    exportLogs()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                        .frame(width: 34, height: 30)
                        .background(SXTheme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(console.entries.isEmpty)

                Button {
                    showClearConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                        .frame(width: 34, height: 30)
                        .background(SXTheme.fill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(console.entries.isEmpty && console.runs.isEmpty)
            }

            if mode == .logs {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        levelChip(nil, title: "All")
                        ForEach(LogLevel.allCases) { level in
                            levelChip(level, title: level.title)
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                HStack {
                    Text("\(runs.count) recorded run\(runs.count == 1 ? "" : "s")")
                        .font(.system(size: 11))
                        .foregroundColor(SXTheme.textTertiary)
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(SXTheme.background)
    }

    private func levelChip(_ level: LogLevel?, title: String) -> some View {
        Button {
            selectedLevel = level
        } label: {
            HStack(spacing: 5) {
                if let level {
                    Circle()
                        .fill(color(for: level))
                        .frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(selectedLevel == level ? .white : SXTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(selectedLevel == level ? SXTheme.accent : SXTheme.fill)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if mode == .logs {
            logsContent
        } else {
            runsContent
        }
    }

    private var logsContent: some View {
        Group {
            if logs.isEmpty {
                SXEmptyState(
                    icon: "terminal",
                    title: searchText.isEmpty ? "Console is empty" : "Nothing matches",
                    message: searchText.isEmpty
                        ? "Run a script and its console.log output will appear here."
                        : "Try another search or log level."
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(logs) { entry in
                                logRow(entry)
                                    .id(entry.id)
                            }
                            Color.clear.frame(height: 50)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    }
                    .onChange(of: logs.count) { _ in
                        if let last = logs.last {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
    }

    private func logRow(_ entry: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(entry.date.formatted(date: .omitted, time: .standard))
                .font(.system(size: 9, design: .monospaced))
                .foregroundColor(SXTheme.textTertiary)
                .frame(width: 62, alignment: .leading)
                .padding(.top, 2)

            Image(systemName: entry.level.symbolName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(color(for: entry.level))
                .frame(width: 14)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.scriptName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                        .lineLimit(1)
                    if let line = entry.line {
                        Text(":\(line)")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(SXTheme.textTertiary)
                    }
                    Spacer(minLength: 0)
                }
                Text(entry.message)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(
                        entry.level == .error ? SXTheme.error : SXTheme.textPrimary
                    )
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(
            entry.level == .error
                ? SXTheme.errorSoft.opacity(0.5)
                : Color.clear
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contextMenu {
            Button {
                UIPasteboard.general.string = entry.message
                app.showToast("Copied")
            } label: {
                Label("Copy Message", systemImage: "doc.on.doc")
            }
        }
    }

    private var runsContent: some View {
        Group {
            if runs.isEmpty {
                SXEmptyState(
                    icon: "clock.arrow.circlepath",
                    title: "No runs yet",
                    message: "Execute a script to see its result, duration and output."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(runs) { run in
                            runRow(run)
                        }
                        Color.clear.frame(height: 50)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
            }
        }
    }

    private func runRow(_ run: RunRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: run.outcome.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(color(for: run.outcome))

                Text(run.scriptName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(SXTheme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(run.outcome.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(color(for: run.outcome))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(color(for: run.outcome).opacity(0.13))
                    .clipShape(Capsule())
            }

            HStack(spacing: 10) {
                Label(
                    run.startedAt.formatted(date: .abbreviated, time: .standard),
                    systemImage: "calendar"
                )
                Label(
                    String(format: "%.0f ms", run.duration * 1000),
                    systemImage: "timer"
                )
            }
            .font(.system(size: 10))
            .foregroundColor(SXTheme.textTertiary)

            if let error = run.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(SXTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            if let output = run.output, !output.isEmpty {
                Text(output)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(SXTheme.textSecondary)
                    .lineLimit(4)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(SXTheme.secondaryBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(SXTheme.separator, lineWidth: 1)
        )
        .contextMenu {
            Button {
                UIPasteboard.general.string = run.output ?? run.errorMessage ?? ""
                app.showToast("Copied")
            } label: {
                Label("Copy Output", systemImage: "doc.on.doc")
            }
        }
    }

    // MARK: - Helpers

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .log, .info: return SXTheme.textSecondary
        case .warning: return SXTheme.warning
        case .error: return SXTheme.error
        case .system: return SXTheme.accent
        }
    }

    private func color(for outcome: RunOutcome) -> Color {
        switch outcome {
        case .success: return SXTheme.success
        case .failure: return SXTheme.error
        case .stopped, .timedOut: return SXTheme.warning
        }
    }

    private func exportLogs() {
        var lines: [String] = []
        lines.append("Scriptable X console export")
        lines.append(Date().formatted(date: .complete, time: .standard))
        lines.append("")
        for entry in logs {
            lines.append(
                "\(entry.date.formatted(date: .omitted, time: .standard)) "
                    + "[\(entry.level.title)] \(entry.scriptName): \(entry.message)"
            )
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptableX-Console.txt")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            shareItem = ShareItem(url: url)
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}
