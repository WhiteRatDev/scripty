import Foundation
import ScriptableXCore

/// A conservative JavaScript re-indenter.
///
/// FORMAT only normalises indentation and trailing whitespace. It never moves
/// code between lines, so it cannot change program behaviour. Lines inside
/// template literals are preserved verbatim because whitespace there is data.
public enum JavaScriptFormatter {
    public static func format(_ source: String, tabWidth: Int = 4) -> String {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let unit = String(repeating: " ", count: max(2, tabWidth))
        var lines = normalized.components(separatedBy: "\n")
        var state = ScannerState()
        var level = 0
        var output: [String] = []

        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeLast()
        }

        for rawLine in lines {
            let insideTemplateAtStart = state.inTemplate
            if insideTemplateAtStart {
                output.append(rawLine)
                _ = scan(rawLine, state: &state)
                continue
            }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if output.last?.isEmpty != true {
                    output.append("")
                }
                continue
            }

            var lineLevel = level
            if trimmed.hasPrefix("}") {
                lineLevel = max(0, lineLevel - 1)
            }
            output.append(String(repeating: unit, count: lineLevel) + trimmed)
            level = max(0, level + delta(trimmed, state: &state))
        }

        while output.last?.isEmpty == true {
            output.removeLast()
        }
        return output.joined(separator: "\n") + "\n"
    }

    private struct ScannerState {
        var inSingle = false
        var inDouble = false
        var inTemplate = false
        var inBlockComment = false
        var inLineComment = false
        var escaped = false
    }

    private static func delta(_ line: String, state: inout ScannerState) -> Int {
        scan(line, state: &state)
    }

    @discardableResult
    private static func scan(_ line: String, state: inout ScannerState) -> Int {
        let characters = Array(line)
        var delta = 0
        var index = 0
        state.inLineComment = false

        while index < characters.count {
            let character = characters[index]
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil

            if state.escaped {
                state.escaped = false
                index += 1
                continue
            }

            if state.inLineComment {
                break
            }

            if state.inBlockComment {
                if character == "*", next == "/" {
                    state.inBlockComment = false
                    index += 2
                    continue
                }
                index += 1
                continue
            }

            if state.inSingle || state.inDouble || state.inTemplate {
                if character == "\\" {
                    state.escaped = true
                    index += 1
                    continue
                }
                if state.inSingle, character == "'" {
                    state.inSingle = false
                } else if state.inDouble, character == "\"" {
                    state.inDouble = false
                } else if state.inTemplate, character == "`" {
                    state.inTemplate = false
                }
                index += 1
                continue
            }

            if character == "/", next == "/" {
                state.inLineComment = true
                break
            }
            if character == "/", next == "*" {
                state.inBlockComment = true
                index += 2
                continue
            }
            if character == "'" {
                state.inSingle = true
            } else if character == "\"" {
                state.inDouble = true
            } else if character == "`" {
                state.inTemplate = true
            } else if character == "{" {
                delta += 1
            } else if character == "}" {
                delta -= 1
            }
            index += 1
        }

        return delta
    }
}
