import Foundation

public struct ScriptArguments: Codable, Equatable, Sendable {
    public var queryParameters: [String: String]
    public var text: String?
    public var shortcutName: String?

    public init(
        queryParameters: [String: String] = [:],
        text: String? = nil,
        shortcutName: String? = nil
    ) {
        self.queryParameters = queryParameters
        self.text = text
        self.shortcutName = shortcutName
    }

    public static let empty = ScriptArguments()
}

public struct AppSettings: Codable, Equatable, Sendable {
    public enum Appearance: String, Codable, CaseIterable, Identifiable, Sendable {
        case system
        case dark
        case light

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .system: return "System"
            case .dark: return "Dark"
            case .light: return "Light"
            }
        }
    }

    public var appearance: Appearance
    public var editorFontSize: Double
    public var editorLineWrapping: Bool
    public var editorShowLineNumbers: Bool
    public var editorShowInvisibleCharacters: Bool
    public var editorTabWidth: Int
    public var autoSave: Bool
    public var autoSaveDelay: Double
    public var scriptTimeLimit: Double
    public var widgetTimeLimit: Double
    public var requestTimeout: Double
    public var allowNetwork: Bool
    public var confirmExternalRuns: Bool
    public var hapticsEnabled: Bool
    public var defaultWidgetScriptID: UUID?
    public var widgetRefreshMinutes: Int
    public var historyEnabled: Bool
    public var historyLimit: Int
    public var consoleRetentionLimit: Int

    public init() {
        appearance = .dark
        editorFontSize = 14
        editorLineWrapping = true
        editorShowLineNumbers = true
        editorShowInvisibleCharacters = false
        editorTabWidth = 4
        autoSave = true
        autoSaveDelay = 1.5
        scriptTimeLimit = 30
        widgetTimeLimit = 20
        requestTimeout = 30
        allowNetwork = true
        confirmExternalRuns = true
        hapticsEnabled = true
        defaultWidgetScriptID = nil
        widgetRefreshMinutes = 30
        historyEnabled = true
        historyLimit = 30
        consoleRetentionLimit = 800
    }

    private enum CodingKeys: String, CodingKey {
        case appearance
        case editorFontSize
        case editorLineWrapping
        case editorShowLineNumbers
        case editorShowInvisibleCharacters
        case editorTabWidth
        case autoSave
        case autoSaveDelay
        case scriptTimeLimit
        case widgetTimeLimit
        case requestTimeout
        case allowNetwork
        case confirmExternalRuns
        case hapticsEnabled
        case defaultWidgetScriptID
        case widgetRefreshMinutes
        case historyEnabled
        case historyLimit
        case consoleRetentionLimit
    }

    public init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance)
            ?? defaults.appearance
        editorFontSize = try container.decodeIfPresent(Double.self, forKey: .editorFontSize)
            ?? defaults.editorFontSize
        editorLineWrapping = try container.decodeIfPresent(Bool.self, forKey: .editorLineWrapping)
            ?? defaults.editorLineWrapping
        editorShowLineNumbers = try container.decodeIfPresent(Bool.self, forKey: .editorShowLineNumbers)
            ?? defaults.editorShowLineNumbers
        editorShowInvisibleCharacters = try container.decodeIfPresent(Bool.self, forKey: .editorShowInvisibleCharacters)
            ?? defaults.editorShowInvisibleCharacters
        editorTabWidth = try container.decodeIfPresent(Int.self, forKey: .editorTabWidth)
            ?? defaults.editorTabWidth
        autoSave = try container.decodeIfPresent(Bool.self, forKey: .autoSave)
            ?? defaults.autoSave
        autoSaveDelay = try container.decodeIfPresent(Double.self, forKey: .autoSaveDelay)
            ?? defaults.autoSaveDelay
        scriptTimeLimit = try container.decodeIfPresent(Double.self, forKey: .scriptTimeLimit)
            ?? defaults.scriptTimeLimit
        widgetTimeLimit = try container.decodeIfPresent(Double.self, forKey: .widgetTimeLimit)
            ?? defaults.widgetTimeLimit
        requestTimeout = try container.decodeIfPresent(Double.self, forKey: .requestTimeout)
            ?? defaults.requestTimeout
        allowNetwork = try container.decodeIfPresent(Bool.self, forKey: .allowNetwork)
            ?? defaults.allowNetwork
        confirmExternalRuns = try container.decodeIfPresent(Bool.self, forKey: .confirmExternalRuns)
            ?? defaults.confirmExternalRuns
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled)
            ?? defaults.hapticsEnabled
        defaultWidgetScriptID = try container.decodeIfPresent(UUID.self, forKey: .defaultWidgetScriptID)
        widgetRefreshMinutes = try container.decodeIfPresent(Int.self, forKey: .widgetRefreshMinutes)
            ?? defaults.widgetRefreshMinutes
        historyEnabled = try container.decodeIfPresent(Bool.self, forKey: .historyEnabled)
            ?? defaults.historyEnabled
        historyLimit = try container.decodeIfPresent(Int.self, forKey: .historyLimit)
            ?? defaults.historyLimit
        consoleRetentionLimit = try container.decodeIfPresent(Int.self, forKey: .consoleRetentionLimit)
            ?? defaults.consoleRetentionLimit
    }
}
