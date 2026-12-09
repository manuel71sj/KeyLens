import Testing
@testable import KeyLens

struct KeyboardAndExportTests {
    @Test func analyzesOccupiedConflictAndFreeSlotsAndReverseLookups() {
        let newTab = ShortcutItem(title: "새로운 탭", path: ["파일"], shortcut: "⌘T")
        let reopenTab = ShortcutItem(title: "닫힌 탭 다시 열기", path: ["파일"], shortcut: "⇧⌘T")
        let spotlightOverlap = ShortcutItem(title: "빠른 열기", path: ["편집"], shortcut: "⌘Space")
        let groups = [
            ShortcutGroup(title: "파일", items: [newTab, reopenTab]),
            ShortcutGroup(title: "편집", items: [spotlightOverlap]),
        ]
        let systemShortcuts: [ShortcutCombo: String] = [
            ShortcutCombo(modifiers: [.command], keyLabel: "Space"): "Spotlight",
        ]

        let slots = KeyboardSlotAnalyzer.analyze(
            groups: groups,
            modifiers: [.command],
            systemShortcuts: systemShortcuts
        )

        #expect(slots["T"] == .occupied(items: [newTab]))
        #expect(slots["Space"] == .systemConflict(description: "Spotlight", items: [spotlightOverlap]))
        #expect(slots["K"] == .free)

        let reverseT = KeyboardSlotAnalyzer.reverseLookup(keyLabel: "t", in: groups)
        #expect(reverseT.map(\.shortcut) == ["⌘T", "⇧⌘T"])
    }

    @Test func exportsMarkdownTableWithPipeEscaping() {
        let groups = [
            ShortcutGroup(
                title: "편집 | 보기",
                items: [
                    ShortcutItem(title: "분할 | 토글", path: ["편집 | 보기", "창"], shortcut: "⌘\\"),
                    ShortcutItem(title: "다음 윈도우", path: ["편집 | 보기"], shortcut: "⌘`"),
                ]
            ),
        ]

        let markdown = MarkdownExporter.export(appName: "Safari", groups: groups)
        #expect(markdown.contains("# Safari 단축키"))
        #expect(markdown.contains("| 카테고리 | 메뉴 | 단축키 |"))
        #expect(markdown.contains("| 편집 \\| 보기 | 창 > 분할 \\| 토글 | `⌘\\` |"))
        #expect(markdown.contains("| 편집 \\| 보기 | 다음 윈도우 | `` ⌘` `` |"))
        #expect(MarkdownExporter.export(appName: "Safari", groups: []).isEmpty)
    }
}
