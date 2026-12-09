import Testing
@testable import KeyLens

struct ShortcutFilterTests {
    private let sampleGroups: [ShortcutGroup] = [
        ShortcutGroup(
            title: "파일",
            items: [
                ShortcutItem(title: "새로운 탭", path: ["파일"], shortcut: "⌘T"),
                ShortcutItem(title: "탭 닫기", path: ["파일"], shortcut: "⌘W"),
                ShortcutItem(title: "Close Window", path: ["파일"], shortcut: "⇧⌘W"),
            ]
        ),
        ShortcutGroup(
            title: "보기",
            items: [
                ShortcutItem(title: "확대", path: ["보기", "텍스트 크기"], shortcut: "⌘+"),
                ShortcutItem(title: "전체 화면 시작", path: ["보기"], shortcut: "⌃⌘F"),
                ShortcutItem(title: "사이드바 토글", path: ["보기"], shortcut: "⌥⌘S"),
            ]
        ),
    ]

    @Test func emptyQueryReturnsAllGroups() {
        #expect(ShortcutFilter.filter(sampleGroups, query: "").count == 2)
        #expect(ShortcutFilter.filter(sampleGroups, query: "   ").count == 2)
    }

    @Test func matchesTitleAndSubmenuPath() {
        let byKoreanTitle = ShortcutFilter.filter(sampleGroups, query: "새로운 탭")
        #expect(byKoreanTitle.flatMap(\.items).map(\.title) == ["새로운 탭"])

        let byEnglishTitleCaseInsensitive = ShortcutFilter.filter(sampleGroups, query: "close window")
        #expect(byEnglishTitleCaseInsensitive.flatMap(\.items).map(\.title) == ["Close Window"])

        let bySubmenuPath = ShortcutFilter.filter(sampleGroups, query: "텍스트 크기 확대")
        #expect(bySubmenuPath.flatMap(\.items).map(\.title) == ["확대"])
    }

    @Test func matchesShortcutSymbolsAndEnglishAliases() {
        let bySymbol = ShortcutFilter.filter(sampleGroups, query: "⌘+")
        #expect(bySymbol.flatMap(\.items).map(\.title) == ["확대"])

        let byCmdAlias = ShortcutFilter.filter(sampleGroups, query: "cmd w")
        #expect(byCmdAlias.flatMap(\.items).map(\.title) == ["탭 닫기", "Close Window"])

        let byShiftCmdAlias = ShortcutFilter.filter(sampleGroups, query: "shift cmd w")
        #expect(byShiftCmdAlias.flatMap(\.items).map(\.title) == ["Close Window"])

        let byOptAndCtrlAlias = ShortcutFilter.filter(sampleGroups, query: "opt s")
        #expect(byOptAndCtrlAlias.flatMap(\.items).map(\.title) == ["사이드바 토글"])

        let byCtrlAlias = ShortcutFilter.filter(sampleGroups, query: "ctrl cmd f")
        #expect(byCtrlAlias.flatMap(\.items).map(\.title) == ["전체 화면 시작"])
    }

    @Test func aliasQueryDoesNotFalseMatchUnrelatedShortcutsOrMenuText() {
        let groups = sampleGroups + [
            ShortcutGroup(
                title: "Window",
                items: [ShortcutItem(title: "Minimize", path: ["Window"], shortcut: "⌘M")]
            ),
        ]

        #expect(ShortcutFilter.filter(groups, query: "cmd c").isEmpty)
        #expect(ShortcutFilter.filter(groups, query: "cmd w").flatMap(\.items).map(\.title) == ["탭 닫기", "Close Window"])
        #expect(ShortcutFilter.filter(groups, query: "shift cmd s").isEmpty)
    }

    @Test func returnsEmptyWhenNothingMatches() {
        let result = ShortcutFilter.filter(sampleGroups, query: "존재하지않는단축키")
        #expect(result.isEmpty)
    }
}
