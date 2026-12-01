import SwiftUI
import UIKit

public enum WidgetColorParser {
    public static func color(_ value: String?) -> Color? {
        guard let value, !value.isEmpty else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            return Color(sxHex: trimmed)
        }
        if trimmed.hasPrefix("rgb(") || trimmed.hasPrefix("rgba(") {
            return parseRGB(trimmed)
        }
        switch trimmed.lowercased() {
        case "clear", "transparent": return .clear
        case "black": return .black
        case "white": return .white
        case "gray", "grey": return Color(hex: 0x8E8E93)
        case "red": return .red
        case "green": return .green
        case "blue": return .blue
        case "orange": return .orange
        case "yellow": return .yellow
        case "purple": return .purple
        case "pink": return .pink
        case "teal": return .teal
        case "indigo": return .indigo
        case "mint": return .mint
        case "cyan": return .cyan
        case "brown": return .brown
        case "primary": return SXTheme.textPrimary
        case "secondary": return SXTheme.textSecondary
        case "accent": return SXTheme.accent
        case "background": return SXTheme.background
        default:
            return Color(sxHex: trimmed)
        }
    }

    private static func parseRGB(_ value: String) -> Color? {
        guard let open = value.firstIndex(of: "("),
              let close = value.lastIndex(of: ")") else {
            return nil
        }
        let numbers = value[value.index(after: open)..<close]
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count >= 3 else {
            return nil
        }
        return Color(
            .sRGB,
            red: numbers[0] / 255,
            green: numbers[1] / 255,
            blue: numbers[2] / 255,
            opacity: numbers.count > 3 ? numbers[3] : 1
        )
    }
}

public struct WidgetNodeView: View {
    public let node: WidgetNode
    public let isRoot: Bool

    public init(node: WidgetNode, isRoot: Bool = false) {
        self.node = node
        self.isRoot = isRoot
    }

    public var body: some View {
        applyURL(
            decorations(base)
        )
    }

    // MARK: - Base content

    private var base: AnyView {
        switch node.kind {
        case .list:
            return AnyView(childrenView(layout: "vertical", spacing: node.spacing ?? 8))
        case .stack:
            return AnyView(
                childrenView(
                    layout: node.layout ?? "vertical",
                    spacing: node.spacing ?? 6
                )
            )
        case .text:
            return AnyView(textView)
        case .image:
            return AnyView(imageView)
        case .spacer:
            return AnyView(spacerView)
        case .date:
            return AnyView(dateView)
        }
    }

    private func childrenView(layout: String, spacing: Double) -> some View {
        let children = node.children ?? []
        let horizontal = layout.lowercased() == "horizontal"
        let alignment = node.alignment?.lowercased()
        let verticalAlignment: VerticalAlignment = alignment == "trailing"
            ? .bottom
            : alignment == "center" ? .center : .top
        let horizontalAlignment: HorizontalAlignment = alignment == "trailing"
            ? .trailing
            : alignment == "center" ? .center : .leading

        return Group {
            if horizontal {
                HStack(alignment: verticalAlignment, spacing: CGFloat(spacing)) {
                    ForEach(children.indices, id: \.self) { index in
                        WidgetNodeView(node: children[index])
                            .frame(
                                maxWidth: children[index].kind == .spacer ? nil : .infinity,
                                alignment: .leading
                            )
                    }
                }
            } else {
                VStack(alignment: horizontalAlignment, spacing: CGFloat(spacing)) {
                    ForEach(children.indices, id: \.self) { index in
                        let child = children[index]
                        if child.kind == .spacer {
                            WidgetNodeView(node: child)
                        } else {
                            WidgetNodeView(node: child)
                                .frame(maxWidth: .infinity, alignment: alignmentFor(child))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isRoot ? .infinity : nil, alignment: .topLeading)
    }

    private func alignmentFor(_ child: WidgetNode) -> Alignment {
        switch (child.alignment ?? node.alignment)?.lowercased() {
        case "center": return .center
        case "trailing", "right": return .trailing
        default: return .leading
        }
    }

    private var textView: some View {
        Text(node.text ?? "")
            .font(font(node.font))
            .foregroundColor(WidgetColorParser.color(node.color) ?? SXTheme.textPrimary)
            .opacity(node.textOpacity ?? 1)
            .lineLimit(node.lineLimit)
            .multilineTextAlignment(textAlignment)
            .minimumScaleFactor(node.minimumScaleFactor ?? 0.5)
            .frame(
                maxWidth: .infinity,
                alignment: node.textAlignment.map(alignment(for:)) ?? .leading
            )
    }

    private var textAlignment: TextAlignment {
        switch (node.textAlignment ?? node.alignment)?.lowercased() {
        case "center": return .center
        case "trailing", "right": return .trailing
        default: return .leading
        }
    }

    private func alignment(for value: String) -> Alignment {
        switch value.lowercased() {
        case "center": return .center
        case "trailing", "right": return .trailing
        default: return .leading
        }
    }

    @ViewBuilder
    private var imageView: some View {
        if let image = resolvedImage() {
            let content = Image(uiImage: image)
                .resizable()
                .scaledToFit()
            content
                .frame(
                    width: node.imageWidth.map { CGFloat($0) },
                    height: node.imageHeight.map { CGFloat($0) }
                )
                .foregroundColor(WidgetColorParser.color(node.tintColor))
        } else if let symbol = symbolName() {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .frame(
                    width: node.imageWidth.map { CGFloat($0) } ?? 24,
                    height: node.imageHeight.map { CGFloat($0) } ?? 24
                )
                .foregroundColor(WidgetColorParser.color(node.tintColor) ?? SXTheme.textPrimary)
        } else {
            Image(systemName: "photo")
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)
                .foregroundColor(SXTheme.textTertiary)
        }
    }

    private var spacerView: some View {
        Spacer(minLength: node.length.map { CGFloat($0) })
    }

    @ViewBuilder
    private var dateView: some View {
        let date = node.date ?? Date()
        let style = node.dateStyle?.lowercased() ?? "time"
        Group {
            switch style {
            case "date":
                Text(date, style: .date)
            case "relative":
                Text(date, style: .relative)
            case "timer":
                Text(date, style: .timer)
            default:
                Text(date, style: .time)
            }
        }
        .font(font(node.font))
        .foregroundColor(WidgetColorParser.color(node.color) ?? SXTheme.textPrimary)
        .opacity(node.textOpacity ?? 1)
    }

    // MARK: - Decoration

    private func decorations<V: View>(_ content: V) -> AnyView {
        var value = AnyView(content.padding(edgeInsets))
        if let radius = node.cornerRadius, radius > 0 {
            value = AnyView(
                value.background(
                    RoundedRectangle(cornerRadius: CGFloat(radius), style: .continuous)
                        .fill(WidgetColorParser.color(node.backgroundColor) ?? Color.clear)
                )
            )
        } else if WidgetColorParser.color(node.backgroundColor) != nil {
            value = AnyView(
                value.background(WidgetColorParser.color(node.backgroundColor) ?? Color.clear)
            )
        }
        if let width = node.borderWidth, width > 0 {
            value = AnyView(
                value.overlay(
                    RoundedRectangle(
                        cornerRadius: CGFloat(node.cornerRadius ?? 0),
                        style: .continuous
                    )
                    .stroke(
                        WidgetColorParser.color(node.borderColor) ?? SXTheme.separator,
                        lineWidth: CGFloat(width)
                    )
                )
            )
        }
        if let opacity = node.opacity {
            value = AnyView(value.opacity(opacity))
        }
        return value
    }

    private func applyURL<V: View>(_ content: V) -> AnyView {
        guard let raw = node.url, let url = URL(string: raw) else {
            return AnyView(content)
        }
        return AnyView(Link(destination: url) { content })
    }

    private var edgeInsets: EdgeInsets {
        guard let padding = node.padding else {
            return EdgeInsets()
        }
        return EdgeInsets(
            top: CGFloat(padding.top),
            leading: CGFloat(padding.leading),
            bottom: CGFloat(padding.bottom),
            trailing: CGFloat(padding.trailing)
        )
    }

    private func font(_ value: WidgetFont?) -> Font {
        guard let value else {
            return .system(size: 14)
        }
        let weight = SXUIFont.fontWeight(named: value.weight)
        let design: Font.Design
        switch value.design.lowercased() {
        case "monospaced": design = .monospaced
        case "serif": design = .serif
        case "rounded": design = .rounded
        default: design = .default
        }
        var font: Font
        if let name = value.name, !name.isEmpty {
            font = .custom(name, size: CGFloat(value.size)).weight(weight)
        } else {
            font = .system(size: CGFloat(value.size), weight: weight, design: design)
        }
        if value.italic {
            font = font.italic()
        }
        return font
    }

    // MARK: - Images

    private func symbolName() -> String? {
        guard let raw = node.image, !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("sf-symbol:") {
            return String(raw.dropFirst("sf-symbol:".count))
        }
        if raw.hasPrefix("symbol:") {
            return String(raw.dropFirst("symbol:".count))
        }
        if raw.hasPrefix("data:") || raw.contains("/") || raw.hasSuffix(".png")
            || raw.hasSuffix(".jpg") || raw.hasSuffix(".jpeg") {
            return nil
        }
        return raw
    }

    private func resolvedImage() -> UIImage? {
        guard let raw = node.image, !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("data:image") {
            guard let comma = raw.firstIndex(of: ",") else {
                return nil
            }
            let base64 = String(raw[raw.index(after: comma)...])
            guard let data = Data(base64Encoded: base64) else {
                return nil
            }
            return UIImage(data: data)
        }
        if raw.hasPrefix("base64:") {
            let base64 = String(raw.dropFirst("base64:".count))
            guard let data = Data(base64Encoded: base64) else {
                return nil
            }
            return UIImage(data: data)
        }
        // Relative paths inside the shared Documents directory.
        guard !raw.hasPrefix("sf-symbol:"),
              !raw.hasPrefix("symbol:"),
              let url = try? PathGuard.resolve(raw, within: AppGroup.documentsURL),
              let image = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        return image
    }
}

public struct WidgetSpecView: View {
    public let spec: WidgetSpec

    public init(spec: WidgetSpec) {
        self.spec = spec
    }

    public var body: some View {
        Group {
            if let message = spec.error {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Widget error", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SXTheme.error)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundColor(SXTheme.textSecondary)
                        .lineLimit(6)
                    Spacer(minLength: 0)
                    Text(spec.scriptName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(SXTheme.textTertiary)
                }
                .padding(12)
            } else if let root = spec.root {
                WidgetNodeView(node: root, isRoot: true)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 22))
                        .foregroundColor(SXTheme.textTertiary)
                    Text("No widget")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(SXTheme.textSecondary)
                    Text("Call Script.setWidget() in your script.")
                        .font(.system(size: 10))
                        .foregroundColor(SXTheme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WidgetColorParser.color(spec.root?.backgroundColor ?? nil) ?? SXTheme.secondaryBackground)
    }
}
