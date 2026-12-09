import Foundation

/// Exports filtered shortcut groups into a Markdown table string.
nonisolated enum MarkdownExporter {
    static func export(appName: String, groups: [ShortcutGroup]) -> String {
        let nonEmptyGroups = groups.filter { !$0.items.isEmpty }
        guard !nonEmptyGroups.isEmpty else { return "" }

        var lines: [String] = []
        let trimmedApp = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedApp.isEmpty {
            lines.append("# \(escapeCell(trimmedApp)) 단축키")
            lines.append("")
        }
        lines.append("| 카테고리 | 메뉴 | 단축키 |")
        lines.append("| --- | --- | --- |")

        for group in nonEmptyGroups {
            let category = escapeCell(group.title)
            for item in group.items {
                let menuText = item.submenuPath.isEmpty
                    ? item.title
                    : "\(item.submenuPath) > \(item.title)"
                let escapedMenu = escapeCell(menuText)
                let codeShortcut = formatInlineCode(escapeCell(item.shortcut))
                lines.append("| \(category) | \(escapedMenu) | \(codeShortcut) |")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func formatInlineCode(_ text: String) -> String {
        var maxRun = 0
        var currentRun = 0
        for ch in text {
            if ch == "`" {
                currentRun += 1
                if currentRun > maxRun { maxRun = currentRun }
            } else {
                currentRun = 0
            }
        }
        let fence = String(repeating: "`", count: maxRun + 1)
        if text.hasPrefix("`") || text.hasSuffix("`") {
            return "\(fence) \(text) \(fence)"
        }
        return "\(fence)\(text)\(fence)"
    }

    private static func escapeCell(_ text: String) -> String {
        text
            .replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}
