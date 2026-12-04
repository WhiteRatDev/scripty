import Foundation

public enum PathGuardError: LocalizedError, Equatable {
    case emptyPath
    case absolutePath
    case outsideRoot
    case invalidName(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPath:
            return "The path is empty."
        case .absolutePath:
            return "Absolute paths are not allowed. Use a path relative to the script directory."
        case .outsideRoot:
            return "The path escapes the script directory."
        case .invalidName(let name):
            return "“\(name)” is not a valid name."
        }
    }
}

/// Resolves user supplied paths inside an allowed root and rejects anything
/// that would escape it. Used by every file system bridge.
public enum PathGuard {
    public static func resolve(_ path: String, within root: URL) throws -> URL {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw PathGuardError.emptyPath
        }
        guard !trimmed.hasPrefix("/"), !trimmed.hasPrefix("~") else {
            throw PathGuardError.absolutePath
        }
        guard !trimmed.contains("\0") else {
            throw PathGuardError.emptyPath
        }
        // Windows-style separators are not meaningful on iOS but accepting
        // them would create surprising shadow paths, so normalise first.
        let normalised = trimmed.replacingOccurrences(of: "\\", with: "/")
        let candidate = root
            .appendingPathComponent(normalised)
            .standardizedFileURL
        let rootPath = canonicalPath(root)
        let candidatePath = canonicalPath(candidate)
        let insideRoot = rootPath == "/"
            ? candidatePath.hasPrefix("/")
            : candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/")
        guard insideRoot else {
            throw PathGuardError.outsideRoot
        }
        return candidate
    }

    /// A directory URL keeps its trailing slash through URL normalisation on
    /// some OS versions, which used to turn the containment check into
    /// `prefix + "//"` and reject every relative path on device. Lexical
    /// normalisation also avoids `/var` vs `/private/var` mismatches between
    /// the root and the candidate.
    private static func canonicalPath(_ url: URL) -> String {
        var path = url.standardizedFileURL.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    public static func validate(scriptName: String) throws -> String {
        let trimmed = scriptName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else {
            throw PathGuardError.invalidName(scriptName)
        }
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t\0")
        if trimmed.rangeOfCharacter(from: forbidden) != nil {
            throw PathGuardError.invalidName(scriptName)
        }
        if trimmed == "." || trimmed == ".." || trimmed.hasPrefix(".") {
            throw PathGuardError.invalidName(scriptName)
        }
        return trimmed
    }

    public static func sanitizedFileName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t\0")
        let cleaned = trimmed
            .components(separatedBy: forbidden)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            return "Script"
        }
        return String(cleaned.prefix(80))
    }

    /// Relative folder paths use forward slashes. Empty string means the root.
    public static func validate(folder: String) throws -> String {
        let trimmed = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ""
        }
        guard !trimmed.hasPrefix("/") else {
            throw PathGuardError.absolutePath
        }
        for component in trimmed.split(separator: "/", omittingEmptySubsequences: false) {
            let name = String(component)
            guard !name.isEmpty, name != ".", name != ".." else {
                throw PathGuardError.invalidName(trimmed)
            }
            _ = try validate(scriptName: name)
        }
        return trimmed
    }
}
