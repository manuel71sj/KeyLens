import Foundation

/// Filters categorized shortcuts by menu title, path, Korean choseong, acronym/fuzzy match,
/// shortcut symbols/aliases, availability, and required modifiers.
nonisolated enum ShortcutFilter {
    private static let aliasToSymbols: [String: [String]] = [
        "cmd": ["⌘"],
        "command": ["⌘"],
        "shift": ["⇧"],
        "opt": ["⌥"],
        "option": ["⌥"],
        "alt": ["⌥"],
        "ctrl": ["⌃"],
        "control": ["⌃"],
        "return": ["↩"],
        "enter": ["↩", "⌤"],
        "tab": ["⇥"],
        "delete": ["⌫"],
        "backspace": ["⌫"],
        "forwarddelete": ["⌦"],
        "del": ["⌦"],
        "esc": ["⎋"],
        "escape": ["⎋"],
    ]

    private static let hangulChoseong: [Character] = [
        "ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ",
        "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ",
    ]

    private static let hangulChoseongSet = Set(hangulChoseong)

    static func filter(
        _ groups: [ShortcutGroup],
        query: String,
        options: FilterOptions = FilterOptions()
    ) -> [ShortcutGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }

        return groups.compactMap { group in
            let candidates = group.items.filter { passesOptions($0, options: options) }
            guard !candidates.isEmpty else { return nil }

            guard !trimmed.isEmpty else {
                return ShortcutGroup(id: group.id, title: group.title, items: candidates)
            }

            let scored: [(item: ShortcutItem, score: Int, index: Int)] = candidates.enumerated().compactMap { index, item in
                guard let score = matchScore(item, groupTitle: group.title, trimmedQuery: trimmed, tokens: tokens) else {
                    return nil
                }
                return (item, score, index)
            }
            guard !scored.isEmpty else { return nil }

            let sortedItems = scored
                .sorted { lhs, rhs in
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                    return lhs.index < rhs.index
                }
                .map(\.item)

            return ShortcutGroup(id: group.id, title: group.title, items: sortedItems)
        }
    }

    private static func passesOptions(_ item: ShortcutItem, options: FilterOptions) -> Bool {
        if options.hiddenKeys.contains(item.stableKey) {
            return false
        }
        if options.availableOnly && !item.isEnabled {
            return false
        }
        if !options.requiredModifiers.isEmpty && !item.modifiers.isSuperset(of: options.requiredModifiers) {
            return false
        }
        return true
    }

    private static func matchScore(
        _ item: ShortcutItem,
        groupTitle: String,
        trimmedQuery: String,
        tokens: [String]
    ) -> Int? {
        var best: Int?

        if matchesMenuText(item, groupTitle: groupTitle, tokens: tokens) {
            best = maxScore(best, item.title.localizedCaseInsensitiveContains(trimmedQuery) ? 100 : 85)
        }

        if let choseongScore = choseongMatchScore(title: item.title, query: trimmedQuery) {
            best = maxScore(best, choseongScore)
        }

        if let fuzzyScore = acronymOrFuzzyScore(title: item.title, tokens: tokens) {
            best = maxScore(best, fuzzyScore)
        }

        if matchesShortcut(item.shortcut, trimmedQuery: trimmedQuery, tokens: tokens) {
            best = maxScore(best, 75)
        }

        return best
    }

    private static func maxScore(_ current: Int?, _ candidate: Int) -> Int {
        guard let current else { return candidate }
        return max(current, candidate)
    }

    private static func matchesMenuText(
        _ item: ShortcutItem,
        groupTitle: String,
        tokens: [String]
    ) -> Bool {
        let text = "\(groupTitle) \(item.fullPath)"
        return tokens.allSatisfy { token in
            text.localizedCaseInsensitiveContains(token)
        }
    }

    private static func matchesShortcut(
        _ shortcut: String,
        trimmedQuery: String,
        tokens: [String]
    ) -> Bool {
        if shortcut.localizedCaseInsensitiveContains(trimmedQuery) {
            return true
        }

        return tokens.allSatisfy { token in
            let candidates = aliasToSymbols[token.lowercased()] ?? [token]
            return candidates.contains { shortcut.localizedCaseInsensitiveContains($0) }
        }
    }

    /// Matches Korean choseong-only queries (e.g. `ㅅㅌ` → `새로운 탭`, `ㅅㄹ` → `새로운 탭`).
    private static func choseongMatchScore(title: String, query: String) -> Int? {
        let compact = query.filter { !$0.isWhitespace }
        guard !compact.isEmpty, compact.allSatisfy({ hangulChoseongSet.contains($0) }) else {
            return nil
        }

        let wordInitials = extractWordChoseongInitials(from: title)
        if !wordInitials.isEmpty {
            if wordInitials == compact { return 95 }
            if wordInitials.hasPrefix(compact) { return 90 }
            if wordInitials.contains(compact) { return 82 }
        }

        let allChoseong = extractAllChoseong(from: title)
        guard !allChoseong.isEmpty else { return nil }
        if allChoseong.contains(compact) { return 80 }
        if isSubsequence(compact, in: allChoseong) { return 70 }
        return nil
    }

    /// Matches single-token ASCII acronyms and subsequences (e.g. `nt` → `New Tab`).
    private static func acronymOrFuzzyScore(title: String, tokens: [String]) -> Int? {
        guard tokens.count == 1 else { return nil }
        let token = tokens[0].lowercased()
        guard token.count >= 2,
              aliasToSymbols[token] == nil,
              token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }

        let words = title
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { $0.lowercased() }
        let initials = String(words.compactMap(\.first))
        if !initials.isEmpty {
            if initials == token { return 92 }
            if initials.hasPrefix(token) { return 86 }
            if initials.contains(token) { return 78 }
        }

        let compactTitle = words.joined()
        if !compactTitle.isEmpty, isSubsequence(token, in: compactTitle) {
            return 60
        }
        return nil
    }

    private static func extractWordChoseongInitials(from text: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace })
        var result = ""
        for word in words {
            if let first = word.first, let ch = choseongCharacter(for: first) {
                result.append(ch)
            }
        }
        return result
    }

    private static func extractAllChoseong(from text: String) -> String {
        var result = ""
        for char in text {
            if let ch = choseongCharacter(for: char) {
                result.append(ch)
            }
        }
        return result
    }

    private static func choseongCharacter(for char: Character) -> Character? {
        if hangulChoseongSet.contains(char) {
            return char
        }
        guard let scalar = char.unicodeScalars.first, char.unicodeScalars.count == 1 else {
            return nil
        }
        let value = scalar.value
        guard (0xAC00...0xD7A3).contains(value) else {
            return nil
        }
        let index = Int((value - 0xAC00) / (21 * 28))
        return hangulChoseong[index]
    }

    private static func isSubsequence(_ needle: String, in haystack: String) -> Bool {
        var needleIndex = needle.startIndex
        for char in haystack {
            if char == needle[needleIndex] {
                needleIndex = needle.index(after: needleIndex)
                if needleIndex == needle.endIndex {
                    return true
                }
            }
        }
        return false
    }
}
