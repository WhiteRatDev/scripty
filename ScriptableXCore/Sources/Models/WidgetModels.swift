import Foundation

public struct WidgetFont: Codable, Equatable, Sendable {
    public var name: String?
    public var size: Double
    public var weight: String
    public var design: String
    public var italic: Bool

    public init(
        name: String? = nil,
        size: Double = 14,
        weight: String = "regular",
        design: String = "default",
        italic: Bool = false
    ) {
        self.name = name
        self.size = size
        self.weight = weight
        self.design = design
        self.italic = italic
    }
}

public struct EdgeInsetValue: Codable, Equatable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(
        top: Double = 0,
        leading: Double = 0,
        bottom: Double = 0,
        trailing: Double = 0
    ) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }
}

/// A flat, JSON friendly representation of a widget element. The JavaScript
/// runtime builds this graph and the widget extension renders it with SwiftUI.
public struct WidgetNode: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case list
        case stack
        case text
        case image
        case spacer
        case date
    }

    public var kind: Kind
    public var children: [WidgetNode]?

    public var text: String?
    public var color: String?
    public var font: WidgetFont?
    public var textOpacity: Double?
    public var lineLimit: Int?
    public var alignment: String?
    public var minimumScaleFactor: Double?

    public var layout: String?
    public var spacing: Double?
    public var padding: EdgeInsetValue?

    public var backgroundColor: String?
    public var cornerRadius: Double?
    public var borderWidth: Double?
    public var borderColor: String?
    public var opacity: Double?

    public var image: String?
    public var imageWidth: Double?
    public var imageHeight: Double?
    public var tintColor: String?

    public var length: Double?
    public var date: Date?
    public var dateStyle: String?
    public var url: String?

    public init(kind: Kind, children: [WidgetNode]? = nil) {
        self.kind = kind
        self.children = children
    }
}

public struct WidgetSpec: Codable, Equatable, Sendable {
    public var scriptID: UUID?
    public var scriptName: String
    public var root: WidgetNode?
    public var refreshAfter: Date?
    /// Precomputed future states. WidgetKit renders each root at its date
    /// without running the script again, so lesson boundaries can appear on
    /// time even when the system delays provider refreshes.
    public var timeline: [WidgetTimelineEntry]?
    public var error: String?
    public var updatedAt: Date

    public init(
        scriptID: UUID? = nil,
        scriptName: String,
        root: WidgetNode? = nil,
        refreshAfter: Date? = nil,
        timeline: [WidgetTimelineEntry]? = nil,
        error: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.scriptID = scriptID
        self.scriptName = scriptName
        self.root = root
        self.refreshAfter = refreshAfter
        self.timeline = timeline
        self.error = error
        self.updatedAt = updatedAt
    }

    public static func failure(scriptName: String, message: String) -> WidgetSpec {
        WidgetSpec(scriptName: scriptName, error: message)
    }
}

/// One precomputed future state of a widget.
public struct WidgetTimelineEntry: Codable, Equatable, Sendable {
    public var date: Date
    public var root: WidgetNode

    public init(date: Date, root: WidgetNode) {
        self.date = date
        self.root = root
    }
}

public enum WidgetTimelineExpansion {
    /// Future entries only, sorted, de-duplicated by date and capped so a
    /// runaway script cannot build an unbounded timeline.
    public static func futureEntries(
        from spec: WidgetSpec,
        now: Date,
        limit: Int = 24
    ) -> [WidgetTimelineEntry] {
        guard let timeline = spec.timeline, limit > 0 else { return [] }
        var seen = Set<Date>()
        var result: [WidgetTimelineEntry] = []
        for entry in timeline.sorted(by: { $0.date < $1.date }) {
            guard entry.date > now else { continue }
            guard seen.insert(entry.date).inserted else { continue }
            result.append(entry)
            if result.count >= limit { break }
        }
        return result
    }
}

public enum WidgetSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    public var previewSize: CGSize {
        switch self {
        case .small: return CGSize(width: 158, height: 158)
        case .medium: return CGSize(width: 338, height: 158)
        case .large: return CGSize(width: 338, height: 354)
        }
    }
}

public enum WidgetRefreshPolicy {
    /// Resolves the next timeline refresh.
    ///
    /// A script usually sets `refreshAfterDate` near the start of its run, so
    /// by the time the timeline provider finishes the script the requested
    /// date can be a few milliseconds inside the 60-second window. Treat that
    /// as "as soon as allowed" instead of discarding it and falling back to the
    /// configured interval.
    public static func nextDate(
        now: Date,
        requested: Date?,
        intervalMinutes: Int
    ) -> Date {
        let interval = TimeInterval(max(15, intervalMinutes) * 60)
        let scheduled = now.addingTimeInterval(interval)
        guard let requested, requested > now else {
            return scheduled
        }
        let earliest = now.addingTimeInterval(60)
        return min(max(requested, earliest), scheduled)
    }
}

public enum WidgetSpecCodec {
    public static func decode(_ json: String) throws -> WidgetSpec {
        guard let data = json.data(using: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return try FileStore.decoder.decode(WidgetSpec.self, from: data)
    }

    public static func encode(_ spec: WidgetSpec) throws -> String {
        let data = try FileStore.encoder.encode(spec)
        guard let string = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return string
    }
}

public struct WidgetInstance: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var scriptID: UUID?
    public var size: WidgetSize
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        scriptID: UUID? = nil,
        size: WidgetSize = .small,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.scriptID = scriptID
        self.size = size
        self.createdAt = createdAt
    }
}
