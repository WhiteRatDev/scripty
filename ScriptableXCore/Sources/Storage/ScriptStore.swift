import Foundation

/// Persistent index of script metadata. File contents stay in plain `.js`
/// files so they remain readable and exportable; this index only stores the
/// extra information Scriptable X needs.
struct ScriptIndex: Codable {
    struct Entry: Codable {
        var id: UUID
        var name: String
        var relPath: String
        var createdAt: Date
        var isFavorite: Bool
        var tags: [String]
        var notes: String
        var lastOpenedAt: Date?
    }

    var entries: [String: Entry] = [:]
    var recentIDs: [UUID] = []
}

public enum ScriptStoreError: LocalizedError {
    case notFound(String)
    case alreadyExists(String)
    case invalidScript(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let name):
            return "No script named “\(name)” was found."
        case .alreadyExists(let name):
            return "A script named “\(name)” already exists."
        case .invalidScript(let reason):
            return "The script is invalid: \(reason)"
        }
    }
}

public final class ScriptStore {
    public static let shared = ScriptStore()

    private let fileManager = FileManager.default
    private let lock = NSRecursiveLock()
    private var index = ScriptIndex()
    private var didLoadIndex = false

    public let rootURL: URL
    private let metaURL: URL
    private let indexURL: URL
    private let historyURL: URL

    public init(rootURL: URL? = nil) {
        let root = rootURL ?? AppGroup.scriptsURL
        self.rootURL = root
        metaURL = root.appendingPathComponent(".scriptablex", isDirectory: true)
        indexURL = metaURL.appendingPathComponent("index.json")
        historyURL = metaURL.appendingPathComponent("history", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: metaURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: historyURL, withIntermediateDirectories: true)
    }

    // MARK: - Reading

    public func allScripts() -> [Script] {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        var scripts: [Script] = []
        for rel in enumerateScriptPaths() {
            if let script = script(relativePath: rel, entry: index.entries[rel]) {
                scripts.append(script)
            }
        }
        pruneMissingEntries(keeping: Set(scripts.map { $0.relativePath }))
        saveIndex()
        return scripts
    }

    public func script(withID id: UUID) -> Script? {
        allScripts().first { $0.id == id }
    }

    public func script(named name: String) -> Script? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allScripts().first {
            $0.name.lowercased() == wanted || $0.fileName.lowercased() == wanted
        }
    }

    public func read(_ script: Script) throws -> String {
        let url = try url(for: script)
        return try FileStore.readString(at: url)
    }

    public func history(for script: Script) -> [ScriptVersion] {
        lock.lock()
        defer { lock.unlock() }
        let folder = historyURL.appendingPathComponent(script.id.uuidString, isDirectory: true)
        guard let urls = try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? FileStore.readJSON(ScriptVersion.self, at: $0) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func folders() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var result: Set<String> = []
        for rel in enumerateScriptPaths() {
            let folder = Script.folder(of: rel)
            guard !folder.isEmpty else { continue }
            var accumulated: [String] = []
            for component in folder.split(separator: "/") {
                accumulated.append(String(component))
                result.insert(accumulated.joined(separator: "/"))
            }
        }
        return result.sorted()
    }

    public func search(_ query: String, in scripts: [Script]) -> [Script] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return scripts
        }
        let needle = trimmed.lowercased()
        return scripts.filter { script in
            if script.name.lowercased().contains(needle) { return true }
            if script.relativePath.lowercased().contains(needle) { return true }
            if script.tags.contains(where: { $0.lowercased().contains(needle) }) { return true }
            let content = (try? read(script)) ?? ""
            return content.lowercased().contains(needle)
        }
    }

    // MARK: - Mutations

    @discardableResult
    public func create(
        name: String,
        folder: String = "",
        content: String = ScriptTemplate.starter
    ) throws -> Script {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let cleanName = try PathGuard.validate(scriptName: name)
        let cleanFolder = try PathGuard.validate(folder: folder)
        guard script(named: cleanName) == nil else {
            throw ScriptStoreError.alreadyExists(cleanName)
        }
        let directory = cleanFolder.isEmpty
            ? rootURL
            : rootURL.appendingPathComponent(cleanFolder, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = uniqueFileName(for: cleanName, in: directory)
        let url = directory.appendingPathComponent(fileName)
        try FileStore.write(content, to: url)
        let rel = relativePath(for: url)
        let now = Date()
        let entry = ScriptIndex.Entry(
            id: UUID(),
            name: cleanName,
            relPath: rel,
            createdAt: now,
            isFavorite: false,
            tags: [],
            notes: "",
            lastOpenedAt: nil
        )
        index.entries[rel] = entry
        saveIndex()
        return script(relativePath: rel, entry: entry)!
    }

    @discardableResult
    public func save(_ content: String, to script: Script) throws -> Script {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let url = try url(for: script)
        let previous = (try? FileStore.readString(at: url)) ?? ""
        if previous != content {
            recordHistory(for: script, content: previous)
        }
        try FileStore.write(content, to: url)
        var updated = script
        updated.modifiedAt = FileStore.modificationDate(of: url) ?? Date()
        if var entry = index.entries[script.relativePath] {
            entry.name = script.name
            index.entries[script.relativePath] = entry
        }
        saveIndex()
        return updated
    }

    @discardableResult
    public func rename(_ script: Script, to newName: String) throws -> Script {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let cleanName = try PathGuard.validate(scriptName: newName)
        guard cleanName != script.name else {
            return script
        }
        if let existing = self.script(named: cleanName), existing.id != script.id {
            throw ScriptStoreError.alreadyExists(cleanName)
        }
        let oldURL = try url(for: script)
        let directory = oldURL.deletingLastPathComponent()
        let newURL = directory.appendingPathComponent(
            uniqueFileName(for: cleanName, in: directory)
        )
        try fileManager.moveItem(at: oldURL, to: newURL)
        let newRel = relativePath(for: newURL)
        index.entries.removeValue(forKey: script.relativePath)
        var entry = ScriptIndex.Entry(
            id: script.id,
            name: cleanName,
            relPath: newRel,
            createdAt: script.createdAt,
            isFavorite: script.isFavorite,
            tags: script.tags,
            notes: script.notes,
            lastOpenedAt: script.lastOpenedAt
        )
        entry.relPath = newRel
        index.entries[newRel] = entry
        saveIndex()
        return self.script(relativePath: newRel, entry: entry)!
    }

    @discardableResult
    public func duplicate(_ script: Script) throws -> Script {
        let content = try read(script)
        let baseName = script.name + " Copy"
        var candidate = baseName
        var counter = 2
        while self.script(named: candidate) != nil {
            candidate = "\(baseName) \(counter)"
            counter += 1
        }
        return try create(name: candidate, folder: script.folder, content: content)
    }

    public func delete(_ script: Script) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let url = try url(for: script)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        index.entries.removeValue(forKey: script.relativePath)
        index.recentIDs.removeAll { $0 == script.id }
        saveIndex()
    }

    @discardableResult
    public func move(_ script: Script, toFolder folder: String) throws -> Script {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let cleanFolder = try PathGuard.validate(folder: folder)
        guard cleanFolder != script.folder else {
            return script
        }
        let directory = cleanFolder.isEmpty
            ? rootURL
            : rootURL.appendingPathComponent(cleanFolder, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let oldURL = try url(for: script)
        let destination = directory.appendingPathComponent(script.fileName)
        let finalURL: URL
        if fileManager.fileExists(atPath: destination.path) {
            finalURL = directory.appendingPathComponent(
                uniqueFileName(for: script.name, in: directory)
            )
        } else {
            finalURL = destination
        }
        try fileManager.moveItem(at: oldURL, to: finalURL)
        let newRel = relativePath(for: finalURL)
        index.entries.removeValue(forKey: script.relativePath)
        let entry = ScriptIndex.Entry(
            id: script.id,
            name: script.name,
            relPath: newRel,
            createdAt: script.createdAt,
            isFavorite: script.isFavorite,
            tags: script.tags,
            notes: script.notes,
            lastOpenedAt: script.lastOpenedAt
        )
        index.entries[newRel] = entry
        saveIndex()
        return self.script(relativePath: newRel, entry: entry)!
    }

    public func createFolder(named name: String, in parent: String = "") throws {
        lock.lock()
        defer { lock.unlock() }
        let cleanName = try PathGuard.validate(scriptName: name)
        let cleanParent = try PathGuard.validate(folder: parent)
        let folder = cleanParent.isEmpty ? cleanName : "\(cleanParent)/\(cleanName)"
        let url = rootURL.appendingPathComponent(folder, isDirectory: true)
        guard !fileManager.fileExists(atPath: url.path) else {
            throw ScriptStoreError.alreadyExists(folder)
        }
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func renameFolder(_ folder: String, to newName: String) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let cleanFolder = try PathGuard.validate(folder: folder)
        let cleanName = try PathGuard.validate(scriptName: newName)
        guard !cleanFolder.isEmpty else {
            throw ScriptStoreError.invalidScript("The root folder cannot be renamed.")
        }
        let oldURL = rootURL.appendingPathComponent(cleanFolder, isDirectory: true)
        let parent = (cleanFolder as NSString).deletingLastPathComponent
        let newRelative = parent.isEmpty ? cleanName : "\(parent)/\(cleanName)"
        let newURL = rootURL.appendingPathComponent(newRelative, isDirectory: true)
        guard !fileManager.fileExists(atPath: newURL.path) else {
            throw ScriptStoreError.alreadyExists(newRelative)
        }
        try fileManager.moveItem(at: oldURL, to: newURL)
        var updatedEntries: [String: ScriptIndex.Entry] = [:]
        for (key, entry) in index.entries {
            if key == cleanFolder || key.hasPrefix(cleanFolder + "/") {
                let suffix = String(key.dropFirst(cleanFolder.count))
                let newKey = newRelative + suffix
                var updated = entry
                updated.relPath = newKey
                updatedEntries[newKey] = updated
            } else {
                updatedEntries[key] = entry
            }
        }
        index.entries = updatedEntries
        saveIndex()
    }

    public func deleteFolder(_ folder: String) throws {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let cleanFolder = try PathGuard.validate(folder: folder)
        guard !cleanFolder.isEmpty else {
            throw ScriptStoreError.invalidScript("The root folder cannot be deleted.")
        }
        let url = rootURL.appendingPathComponent(cleanFolder, isDirectory: true)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        index.entries = index.entries.filter { key, _ in
            key != cleanFolder && !key.hasPrefix(cleanFolder + "/")
        }
        saveIndex()
    }

    public func setFavorite(_ isFavorite: Bool, for script: Script) {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        guard var entry = index.entries[script.relativePath] else {
            return
        }
        entry.isFavorite = isFavorite
        index.entries[script.relativePath] = entry
        saveIndex()
    }

    public func setTags(_ tags: [String], for script: Script) {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        guard var entry = index.entries[script.relativePath] else {
            return
        }
        entry.tags = tags
        index.entries[script.relativePath] = entry
        saveIndex()
    }

    public func markOpened(_ script: Script) {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        guard var entry = index.entries[script.relativePath] else {
            return
        }
        entry.lastOpenedAt = Date()
        index.entries[script.relativePath] = entry
        index.recentIDs.removeAll { $0 == script.id }
        index.recentIDs.insert(script.id, at: 0)
        index.recentIDs = Array(index.recentIDs.prefix(30))
        saveIndex()
    }

    public func recentScripts(limit: Int = 15) -> [Script] {
        lock.lock()
        defer { lock.unlock() }
        loadIndexIfNeeded()
        let scripts = allScripts()
        let byID = Dictionary(uniqueKeysWithValues: scripts.map { ($0.id, $0) })
        return index.recentIDs.compactMap { byID[$0] }.prefix(limit).map { $0 }
    }

    // MARK: - Import / export

    @discardableResult
    public func importScript(from sourceURL: URL) throws -> Script {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        let content = try String(contentsOf: sourceURL, encoding: .utf8)
        let baseName = PathGuard.sanitizedFileName(
            sourceURL.deletingPathExtension().lastPathComponent
        )
        var candidate = baseName
        var counter = 2
        while script(named: candidate) != nil {
            candidate = "\(baseName) \(counter)"
            counter += 1
        }
        return try create(name: candidate, content: content)
    }

    public func exportURL(for script: Script) throws -> URL {
        let content = try read(script)
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("ScriptableXExport", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(
            PathGuard.sanitizedFileName(script.name) + ".js"
        )
        try FileStore.write(content, to: url)
        return url
    }

    public func restore(_ version: ScriptVersion, to script: Script) throws -> Script {
        try save(version.content, to: script)
    }

    // MARK: - History

    private func recordHistory(for script: Script, content: String) {
        let preferences = SettingsStore.load()
        guard preferences.historyEnabled else {
            return
        }
        guard !content.isEmpty, content != ScriptTemplate.starter else {
            return
        }
        let folder = historyURL.appendingPathComponent(script.id.uuidString, isDirectory: true)
        try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let version = ScriptVersion(scriptID: script.id, content: content)
        let url = folder.appendingPathComponent("\(stamp).json")
        try? FileStore.writeJSON(version, to: url)
        let existing = (try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        let sorted = existing.sorted {
            (FileStore.creationDate(of: $0) ?? .distantPast)
                > (FileStore.creationDate(of: $1) ?? .distantPast)
        }
        for stale in sorted.dropFirst(max(1, preferences.historyLimit)) {
            try? fileManager.removeItem(at: stale)
        }
    }

    // MARK: - Helpers

    private func loadIndexIfNeeded() {
        guard !didLoadIndex else {
            return
        }
        didLoadIndex = true
        if let stored = try? FileStore.readJSON(ScriptIndex.self, at: indexURL) {
            index = stored
        }
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: metaURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: historyURL, withIntermediateDirectories: true)
    }

    private func saveIndex() {
        do {
            try FileStore.writeJSON(index, to: indexURL)
        } catch {
            // Index writes are best effort; losing metadata must never take
            // the app down or make a script unreadable.
        }
    }

    private func pruneMissingEntries(keeping paths: Set<String>) {
        index.entries = index.entries.filter { paths.contains($0.key) }
        let validIDs = Set(index.entries.values.map { $0.id })
        index.recentIDs.removeAll { !validIDs.contains($0) }
    }

    private func enumerateScriptPaths() -> [String] {
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var paths: [String] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "js" else { continue }
            if url.path.contains("/.scriptablex/") { continue }
            let rel = relativePath(for: url)
            if !rel.isEmpty {
                paths.append(rel)
            }
        }
        return paths.sorted()
    }

    private func script(
        relativePath rel: String,
        entry: ScriptIndex.Entry?
    ) -> Script? {
        let url = rootURL.appendingPathComponent(rel)
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }
        let modified = FileStore.modificationDate(of: url) ?? Date()
        let created = FileStore.creationDate(of: url) ?? modified
        let resolvedEntry = entry ?? ScriptIndex.Entry(
            id: UUID(),
            name: (rel as NSString).lastPathComponent.replacingOccurrences(of: ".js", with: ""),
            relPath: rel,
            createdAt: created,
            isFavorite: false,
            tags: [],
            notes: "",
            lastOpenedAt: nil
        )
        if entry == nil {
            index.entries[rel] = resolvedEntry
        }
        return Script(
            id: resolvedEntry.id,
            name: resolvedEntry.name,
            relativePath: rel,
            createdAt: resolvedEntry.createdAt,
            modifiedAt: modified,
            isFavorite: resolvedEntry.isFavorite,
            tags: resolvedEntry.tags,
            notes: resolvedEntry.notes,
            lastOpenedAt: resolvedEntry.lastOpenedAt
        )
    }

    private func url(for script: Script) throws -> URL {
        try PathGuard.resolve(script.relativePath, within: rootURL)
    }

    private func relativePath(for url: URL) -> String {
        guard url.path.hasPrefix(rootURL.path) else {
            return url.lastPathComponent
        }
        var rel = String(url.path.dropFirst(rootURL.path.count))
        if rel.hasPrefix("/") {
            rel.removeFirst()
        }
        return rel
    }

    private func uniqueFileName(for name: String, in directory: URL) -> String {
        let base = PathGuard.sanitizedFileName(name)
        var candidate = "\(base).js"
        var counter = 2
        while fileManager.fileExists(
            atPath: directory.appendingPathComponent(candidate).path
        ) {
            candidate = "\(base) \(counter).js"
            counter += 1
        }
        return candidate
    }
}
