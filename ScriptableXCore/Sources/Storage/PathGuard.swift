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

        // Resolve components lexically instead of comparing path strings.
        // On device the app-group root and the URL built from it can disagree
        // on `/var` vs `/private/var` or keep a trailing slash, which made a
        // prefix check reject valid relative paths such as
        // `refresh-demo-state.json`. Walking the components keeps the result
        // anchored to `root` by construction and still rejects escapes.
        var components: [String] = []
        for rawComponent in normalised.split(separator: "/", omittingEmptySubsequences: true) {
            let component = String(rawComponent)
            if component == "." {
                continue
            }
            if component == ".." {
                guard !components.isEmpty else {
                    throw PathGuardError.outsideRoot
                }
                components.removeLast()
                continue
            }
            components.append(component)
        }

        var candidate = root
        for component in components {
            candidate.appendPathComponent(component)
        }
        return candidate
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
