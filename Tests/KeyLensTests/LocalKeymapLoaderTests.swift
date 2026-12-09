import Foundation
import Testing
@testable import KeyLens

struct LocalKeymapLoaderTests {
    @Test func parsesVSCodeKeybindingsJSONCAndRejectsMalformed() {
        let valid = """
        // User keybindings
        [
            /* Command palette */
            {
                "key": "cmd+shift+p",
                "command": "workbench.action.showCommands",
                "when": "resourcePath != //literal/*keep*/",
            },
            {
                "key": "ctrl+k",
                "command": "editor.action.commentLine"
            },
            {
                "key": "cmd+w",
                "command": "-workbench.action.closeActiveEditor"
            },
        ]
        """

        let groups = LocalKeymapLoader.parseVSCodeKeybindings(valid, appLabel: "VS Code")
        #expect(groups.count == 1)
        #expect(groups[0].title == "VS Code")
        #expect(groups[0].items.count == 2)
        #expect(groups[0].items[0].title == "workbench.action.showCommands")
        #expect(groups[0].items[0].shortcut == "⇧⌘P")
        #expect(groups[0].items[0].source == .localKeymap(appLabel: "VS Code"))
        #expect(groups[0].items[1].shortcut == "⌃K")
        #expect(groups[0].items[0].withConflict("Spotlight").source == .localKeymap(appLabel: "VS Code"))

        let malformed = LocalKeymapLoader.parseVSCodeKeybindings("{ not valid json", appLabel: "VS Code")
        #expect(malformed.isEmpty)

        let crlfSample = "[\r\n  // CRLF comment\r\n  {\"key\": \"cmd+k\", \"command\": \"editor.action.clear\"},\r\n]\r\n"
        let crlfGroups = LocalKeymapLoader.parseVSCodeKeybindings(crlfSample, appLabel: "VS Code")
        #expect(crlfGroups.flatMap(\.items).map(\.shortcut) == ["⌘K"])
    }

    @Test func parsesZedKeymapJSONCAndRejectsMalformed() {
        let valid = """
        // Zed keymap
        [
            {
                "context": "Workspace",
                "bindings": {
                    "cmd-shift-p": "command_palette::Toggle",
                    "ctrl-w": null,
                },
            },
        ]
        """

        let groups = LocalKeymapLoader.parseZedKeymap(valid)
        #expect(groups.count == 1)
        #expect(groups[0].items.count == 1)
        #expect(groups[0].items[0].title == "command_palette::Toggle")
        #expect(groups[0].items[0].shortcut == "⇧⌘P")
        #expect(groups[0].items[0].source == .localKeymap(appLabel: "Zed"))

        let malformed = LocalKeymapLoader.parseZedKeymap("[{ invalid")
        #expect(malformed.isEmpty)
    }

    @Test func parsesGhosttyConfigAndIgnoresCommentsOrMalformedLines() {
        let valid = """
        # Ghostty settings
        font-size = 14
        keybind = super+shift+p=toggle_command_palette
        keybind = ctrl+alt+k=clear_screen
        keybind = super+w=unbind
        keybind = malformed_without_action
        """

        let groups = LocalKeymapLoader.parseGhosttyConfig(valid)
        #expect(groups.count == 1)
        #expect(groups[0].title == "Ghostty")
        #expect(groups[0].items.count == 2)
        #expect(groups[0].items[0].title == "toggle_command_palette")
        #expect(groups[0].items[0].shortcut == "⇧⌘P")
        #expect(groups[0].items[0].source == .localKeymap(appLabel: "Ghostty"))
        #expect(groups[0].items[1].shortcut == "⌃⌥K")

        let malformed = LocalKeymapLoader.parseGhosttyConfig("# only comments\nkeybind = missing_equals")
        #expect(malformed.isEmpty)
    }

    @Test func parsesJetBrainsKeymapXMLAndRejectsMalformed() {
        let validXML = """
        <keymap version="1" name="macOS Custom" parent="Mac OS X 10.5+">
          <action id="GotoAction">
            <keyboard-shortcut first-keystroke="meta shift P" />
          </action>
          <action id="CommentByLineComment">
            <keyboard-shortcut first-keystroke="control alt slash" />
          </action>
        </keymap>
        """

        let groups = LocalKeymapLoader.parseJetBrainsKeymap(Data(validXML.utf8))
        #expect(groups.count == 1)
        #expect(groups[0].items.count == 2)
        #expect(groups[0].items[0].title == "GotoAction")
        #expect(groups[0].items[0].shortcut == "⇧⌘P")
        #expect(groups[0].items[0].source == .localKeymap(appLabel: "JetBrains"))
        #expect(groups[0].items[1].shortcut == "⌃⌥/")

        let malformedXML = "<keymap><action id=\"Broken\"><keyboard-shortcut"
        #expect(LocalKeymapLoader.parseJetBrainsKeymap(Data(malformedXML.utf8)).isEmpty)
    }

    @Test func parsesKeyCluExtensionAndRejectsMalformed() {
        let validJSON = """
        {
          "com.example.tool": {
            "Navigation": [
              ["Quick Open", ["cmd", "shift"], "p"]
            ]
          }
        }
        """

        let groups = LocalKeymapLoader.parseKeyCluExtension(Data(validJSON.utf8), bundleID: "com.example.tool")
        #expect(groups.count == 1)
        #expect(groups[0].title == "Navigation")
        #expect(groups[0].items.count == 1)
        #expect(groups[0].items[0].title == "Quick Open")
        #expect(groups[0].items[0].shortcut == "⇧⌘P")
        #expect(groups[0].items[0].source == .customExtension)

        #expect(LocalKeymapLoader.parseKeyCluExtension(Data(validJSON.utf8), bundleID: "com.other.app").isEmpty)
        #expect(LocalKeymapLoader.parseKeyCluExtension(Data("{ broken".utf8), bundleID: "com.example.tool").isEmpty)
    }

    @Test func parsesOfficialKeyCluFormatWithModifierStringAndKeyCode() {
        let json = """
        {
            "com.apple.finder": {
                "Hotkeys": [
                    ["Open Selection", "command", 125],
                    ["Show/Hide dot files", "shift+command", 47],
                    ["Unassigned", "", -1]
                ]
            }
        }
        """

        let groups = LocalKeymapLoader.parseKeyCluExtension(Data(json.utf8), bundleID: "com.apple.finder")
        #expect(groups.count == 1)
        #expect(groups[0].title == "Hotkeys")
        #expect(groups[0].items.count == 2)
        #expect(groups[0].items[0].title == "Open Selection")
        #expect(groups[0].items[0].shortcut == "⌘↓")
        #expect(groups[0].items[1].title == "Show/Hide dot files")
        #expect(groups[0].items[1].shortcut == "⇧⌘.")
    }

    @Test func ensureKeyCluTemplateCreatesParseableFileAndPreservesExisting() throws {
        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyLensTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }

        let createdURL = try LocalKeymapLoader.ensureKeyCluTemplate(
            forBundleID: "com.example.customapp",
            appName: "CustomApp",
            homeDirectory: tempHome
        )
        #expect(FileManager.default.fileExists(atPath: createdURL.path))
        #expect(createdURL.lastPathComponent == "com.example.customapp.keyclu")

        let data = try Data(contentsOf: createdURL)
        let groups = LocalKeymapLoader.parseKeyCluExtension(data, bundleID: "com.example.customapp")
        #expect(groups.count == 1)
        #expect(groups[0].title == "CustomApp 커스텀")
        #expect(groups[0].items.count == 1)
        #expect(groups[0].items[0].shortcut == "⇧⌘K")

        // Calling again must preserve user edits.
        let customContent = Data("{\"com.example.customapp\":{\"Mine\":[[\"Run\",[\"cmd\"],\"r\"]]}}".utf8)
        try customContent.write(to: createdURL)

        let existingURL = try LocalKeymapLoader.ensureKeyCluTemplate(
            forBundleID: "com.example.customapp",
            appName: "CustomApp",
            homeDirectory: tempHome
        )
        #expect(existingURL == createdURL)
        #expect(try Data(contentsOf: existingURL) == customContent)
    }

    @Test func importKeyCluFileCopiesValidFileAndRejectsInvalidJSON() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyLensImportTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let sourceValid = tempRoot.appendingPathComponent("my-app.json")
        let validJSON = """
        {
          "com.example.imported": {
            "Actions": [
              ["Search", ["cmd"], "k"]
            ]
          }
        }
        """
        try Data(validJSON.utf8).write(to: sourceValid)

        let importedURL = try LocalKeymapLoader.importKeyCluFile(from: sourceValid, homeDirectory: tempRoot)
        #expect(importedURL.lastPathComponent == "my-app.keyclu")
        let groups = LocalKeymapLoader.parseKeyCluExtension(
            try Data(contentsOf: importedURL),
            bundleID: "com.example.imported"
        )
        #expect(groups.count == 1)
        #expect(groups[0].items[0].shortcut == "⌘K")

        let sourceInvalid = tempRoot.appendingPathComponent("broken.keyclu")
        try Data("{ invalid json".utf8).write(to: sourceInvalid)
        #expect(throws: LocalKeymapLoader.KeyCluFileError.self) {
            try LocalKeymapLoader.importKeyCluFile(from: sourceInvalid, homeDirectory: tempRoot)
        }

        let sourceUnparseable = tempRoot.appendingPathComponent("empty-shortcuts.keyclu")
        try Data("{\"com.example.empty\":{\"Actions\":[[\"Search\"]]}}".utf8).write(to: sourceUnparseable)
        #expect(throws: LocalKeymapLoader.KeyCluFileError.self) {
            try LocalKeymapLoader.importKeyCluFile(from: sourceUnparseable, homeDirectory: tempRoot)
        }

        // Importing a file with the same name must not overwrite the existing extension.
        #expect(throws: LocalKeymapLoader.KeyCluFileError.self) {
            try LocalKeymapLoader.importKeyCluFile(from: sourceValid, homeDirectory: tempRoot)
        }
    }
}
