import Foundation

public struct Script: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var relativePath: String
    public var folder: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var isFavorite: Bool
    public var tags: [String]
    public var notes: String
    public var lastOpenedAt: Date?

    public var fileName: String {
        (relativePath as NSString).lastPathComponent
    }

    public var displayFolder: String {
        folder.isEmpty ? "Scripts" : folder
    }

    public init(
        id: UUID = UUID(),
        name: String,
        relativePath: String,
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        isFavorite: Bool = false,
        tags: [String] = [],
        notes: String = "",
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.relativePath = relativePath
        self.folder = Self.folder(of: relativePath)
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.isFavorite = isFavorite
        self.tags = tags
        self.notes = notes
        self.lastOpenedAt = lastOpenedAt
    }

    public static func folder(of relativePath: String) -> String {
        let parts = relativePath.split(separator: "/")
        guard parts.count > 1 else {
            return ""
        }
        return parts.dropLast().joined(separator: "/")
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public enum ScriptSortOrder: String, CaseIterable, Identifiable, Sendable {
    case modifiedDescending
    case modifiedAscending
    case nameAscending
    case nameDescending
    case createdDescending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .modifiedDescending: return "Last Modified"
        case .modifiedAscending: return "Oldest Modified"
        case .nameAscending: return "Name A–Z"
        case .nameDescending: return "Name Z–A"
        case .createdDescending: return "Date Created"
        }
    }
}

public enum ScriptFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case favorites
    case recent

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Scripts"
        case .favorites: return "Favorites"
        case .recent: return "Recent"
        }
    }
}

public struct ScriptVersion: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var scriptID: UUID
    public var createdAt: Date
    public var content: String

    public var byteCount: Int {
        content.utf8.count
    }

    public init(
        id: UUID = UUID(),
        scriptID: UUID,
        createdAt: Date = Date(),
        content: String
    ) {
        self.id = id
        self.scriptID = scriptID
        self.createdAt = createdAt
        self.content = content
    }
}

public enum ScriptTemplate {
    public static let starter = """
    // Scriptable X
    // Write JavaScript, then tap Run.

    const now = new Date();
    console.log(`Hello from Scriptable X — ${now.toLocaleString()}`);

    // Fetch something over HTTP:
    // const request = new Request("https://example.com");
    // const text = await request.loadString();
    // console.log(text);
    """
}
