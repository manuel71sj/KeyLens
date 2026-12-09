import Foundation
import os

/// Loads read-only shortcut definitions from developer tool config files and `.keyclu` extensions.
nonisolated final class LocalKeymapLoader: Sendable {
    static let shared = LocalKeymapLoader()

    private struct CacheKey: Hashable, Sendable {
        let path: String
        let scope: String
    }

    private struct CacheEntry: Sendable {
        let modificationDate: Date
        let groups: [ShortcutGroup]
    }

    private struct NormalizedStep: Sendable {
        let shortcut: String
        let modifiers: ShortcutModifiers
        let keyLabel: String
    }

    private static let ghosttyPrefixes = ["global:", "unconsumed:", "all:", "performable:"]

    private static let keyNameMap: [String: String] = [
        "space": "Space",
        "spacebar": "Space",
        "enter": "↩",
        "return": "↩",
        "cr": "↩",
        "kp_enter": "⌤",
        "numpad_enter": "⌤",
        "tab": "⇥",
        "backspace": "⌫",
        "back_space": "⌫",
        "delete": "⌦",
        "del": "⌦",
        "forwarddelete": "⌦",
        "delete_forward": "⌦",
        "escape": "⎋",
        "esc": "⎋",
        "home": "↖",
        "end": "↘",
        "pageup": "⇞",
        "page_up": "⇞",
        "pgup": "⇞",
        "pagedown": "⇟",
        "page_down": "⇟",
        "pgdn": "⇟",
        "left": "←",
        "arrowleft": "←",
        "left_arrow": "←",
        "right": "→",
        "arrowright": "→",
        "right_arrow": "→",
        "up": "↑",
        "arrowup": "↑",
        "up_arrow": "↑",
        "down": "↓",
        "arrowdown": "↓",
        "down_arrow": "↓",
        "plus": "+",
        "minus": "-",
        "equal": "=",
        "equals": "=",
        "comma": ",",
        "period": ".",
        "dot": ".",
        "slash": "/",
        "backslash": "\\",
        "back_slash": "\\",
        "semicolon": ";",
        "quote": "'",
        "apostrophe": "'",
        "backquote": "`",
        "back_quote": "`",
        "grave": "`",
        "bracketleft": "[",
        "open_bracket": "[",
        "bracketright": "]",
        "close_bracket": "]",
    ]

    enum KeyCluFileError: LocalizedError, Sendable {
        case invalidBundleID
        case invalidFormat
        case fileAlreadyExists(String)

        var errorDescription: String? {
            switch self {
            case .invalidBundleID:
                return "앱 번들 ID를 확인할 수 없습니다."
            case .invalidFormat:
                return "유효한 .keyclu JSON 형식이 아닙니다."
            case .fileAlreadyExists(let filename):
                return "이미 같은 이름의 확장 파일(\(filename))이 존재합니다."
            }
        }
    }

    private struct KeyCluSyncState: Codable {
        var checkedBundleIDs: Set<String> = []
    }

    private static let keyCluTreeAPIURL = URL(
        string: "https://api.github.com/repos/Anze/KeyCluExtensions/git/trees/main?recursive=1"
    )!
    private static let keyCluRawBaseURL = "https://raw.githubusercontent.com/Anze/KeyCluExtensions/main/"

    private let cache = OSAllocatedUnfairLock<[CacheKey: CacheEntry]>(initialState: [:])
    private let syncLock = OSAllocatedUnfairLock<KeyCluSyncState?>(initialState: nil)
    private let remoteIndexLock = OSAllocatedUnfairLock<[String: Data]?>(initialState: nil)

    init() {}

    /// Fetches a matching `.keyclu` file from `Anze/KeyCluExtensions` once per bundle ID on first use.
    /// Returns `true` if a new `.keyclu` file was saved locally.
    func syncKeyCluExtensionIfNeeded(forBundleID bundleID: String) async -> Bool {
        guard !bundleID.isEmpty else { return false }

        let home = FileManager.default.homeDirectoryForCurrentUser
        let syncFileURL = home.appendingPathComponent("Library/Application Support/KeyLens/keyclu-sync.json")
        let alreadyChecked = loadSyncState(from: syncFileURL).checkedBundleIDs.contains(bundleID)
        if alreadyChecked {
            return false
        }

        let extensionsDir = Self.extensionsDirectoryURL(homeDirectory: home)
        let targetFile = Self.keyCluFileURL(forBundleID: bundleID, homeDirectory: home)
        if FileManager.default.fileExists(atPath: targetFile.path) {
            markBundleChecked(bundleID, syncFileURL: syncFileURL)
            return false
        }

        guard let fetched = await fetchRemoteKeyCluIndex() else {
            return false
        }

        if let matchedData = fetched.index[bundleID] {
            do {
                try FileManager.default.createDirectory(at: extensionsDir, withIntermediateDirectories: true)
                try matchedData.write(to: targetFile, options: .atomic)
                markBundleChecked(bundleID, syncFileURL: syncFileURL)
                return true
            } catch {
                return false
            }
        }

        if fetched.isComplete {
            markBundleChecked(bundleID, syncFileURL: syncFileURL)
        }
        return false
    }

    /// Returns the directory where `.keyclu` extension files are stored.
    static func extensionsDirectoryURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory.appendingPathComponent("Library/Application Support/KeyLens/extensions", isDirectory: true)
    }

    /// Returns the default `.keyclu` file path for a given bundle identifier.
    static func keyCluFileURL(
        forBundleID bundleID: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        extensionsDirectoryURL(homeDirectory: homeDirectory)
            .appendingPathComponent("\(sanitizedFilename(bundleID)).keyclu")
    }

    /// Creates a starter `.keyclu` template for the given bundle ID if one does not already exist,
    /// preserving any existing file intact.
    static func ensureKeyCluTemplate(
        forBundleID bundleID: String,
        appName: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        let trimmedBundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBundleID.isEmpty else {
            throw KeyCluFileError.invalidBundleID
        }

        let dir = extensionsDirectoryURL(homeDirectory: homeDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let targetURL = keyCluFileURL(forBundleID: trimmedBundleID, homeDirectory: homeDirectory)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            return targetURL
        }

        let trimmedAppName = appName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let groupTitle = trimmedAppName.isEmpty ? "커스텀" : "\(trimmedAppName) 커스텀"
        let template: [String: Any] = [
            trimmedBundleID: [
                groupTitle: [
                    ["예시 단축키", ["cmd", "shift"], "k"]
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: template, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: targetURL, options: .atomic)
        return targetURL
    }

    /// Validates and copies an external `.keyclu` file into the KeyLens extensions directory.
    static func importKeyCluFile(
        from sourceURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> URL {
        let data = try Data(contentsOf: sourceURL)
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let root = raw as? [String: Any],
              let firstBundleID = validKeyCluBundleIDs(in: root, data: data).first else {
            throw KeyCluFileError.invalidFormat
        }

        let dir = extensionsDirectoryURL(homeDirectory: homeDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let rawStem = sourceURL.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = rawStem.isEmpty ? firstBundleID : rawStem
        let targetURL = dir.appendingPathComponent("\(sanitizedFilename(baseName)).keyclu")

        if sourceURL.standardizedFileURL == targetURL.standardizedFileURL {
            return targetURL
        }
        if FileManager.default.fileExists(atPath: targetURL.path) {
            throw KeyCluFileError.fileAlreadyExists(targetURL.lastPathComponent)
        }

        try data.write(to: targetURL, options: .atomic)
        return targetURL
    }

    private static func validKeyCluBundleIDs(in root: [String: Any], data: Data) -> [String] {
        root.keys.sorted().filter { key in
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return false }
            return !parseKeyCluExtension(data, bundleID: key).isEmpty
        }
    }

    /// Loads local keymap and `.keyclu` extension shortcut groups for the given bundle identifier.
    func loadGroups(forBundleID bundleID: String) -> [ShortcutGroup] {
        guard !bundleID.isEmpty else { return [] }

        let home = FileManager.default.homeDirectoryForCurrentUser
        var groups: [ShortcutGroup] = []

        switch bundleID {
        case "com.microsoft.VSCode":
            let url = home.appendingPathComponent("Library/Application Support/Code/User/keybindings.json")
            groups += loadTextFile(url: url, scope: "VS Code") { text in
                Self.parseVSCodeKeybindings(text, appLabel: "VS Code")
            }

        case "com.microsoft.VSCodeInsiders":
            let url = home.appendingPathComponent("Library/Application Support/Code - Insiders/User/keybindings.json")
            groups += loadTextFile(url: url, scope: "VS Code Insiders") { text in
                Self.parseVSCodeKeybindings(text, appLabel: "VS Code Insiders")
            }

        case "com.todesktop.230313mzl4w4u92":
            let url = home.appendingPathComponent("Library/Application Support/Cursor/User/keybindings.json")
            groups += loadTextFile(url: url, scope: "Cursor") { text in
                Self.parseVSCodeKeybindings(text, appLabel: "Cursor")
            }

        case "dev.zed.Zed", "dev.zed.Zed-Preview":
            let url = home.appendingPathComponent(".config/zed/keymap.json")
            groups += loadTextFile(url: url, scope: "Zed") { text in
                Self.parseZedKeymap(text)
            }

        case "com.mitchellh.ghostty":
            let urls = [
                home.appendingPathComponent(".config/ghostty/config"),
                home.appendingPathComponent("Library/Application Support/com.mitchellh.ghostty/config"),
            ]
            var ghosttyItems: [ShortcutItem] = []
            for url in urls {
                let parsed = loadTextFile(url: url, scope: "Ghostty") { text in
                    Self.parseGhosttyConfig(text)
                }
                ghosttyItems += parsed.flatMap(\.items)
            }
            if !ghosttyItems.isEmpty {
                groups.append(ShortcutGroup(title: "Ghostty", items: ghosttyItems))
            }

        default:
            if bundleID.hasPrefix("com.jetbrains.") {
                for url in Self.jetBrainsKeymapURLs(forBundleID: bundleID, homeDirectory: home) {
                    groups += loadCached(url: url, scope: "JetBrains") { data in
                        Self.parseJetBrainsKeymap(data)
                    }
                }
            }
        }

        for url in Self.keyCluExtensionURLs(homeDirectory: home) {
            groups += loadCached(url: url, scope: bundleID) { data in
                Self.parseKeyCluExtension(data, bundleID: bundleID)
            }
        }

        return groups
    }

    // MARK: - Pure Parsers

    /// Parses VS Code / Cursor `keybindings.json` (JSONC) into shortcut groups.
    static func parseVSCodeKeybindings(_ text: String, appLabel: String) -> [ShortcutGroup] {
        let cleaned = stripJSONC(text)
        guard let data = cleaned.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let entries = raw as? [[String: Any]] else {
            return []
        }

        let source = ShortcutSource.localKeymap(appLabel: appLabel)
        var items: [ShortcutItem] = []

        for entry in entries {
            guard let rawKey = entry["key"] as? String,
                  let rawCommand = entry["command"] as? String else {
                continue
            }
            let command = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !command.isEmpty, !command.hasPrefix("-") else {
                continue
            }

            let stepStrings = rawKey
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
            let steps = stepStrings.compactMap { parseComboStep($0, separator: "+") }
            guard !steps.isEmpty, steps.count == stepStrings.count else {
                continue
            }

            items.append(makeItem(title: command, path: [appLabel], steps: steps, source: source))
        }

        guard !items.isEmpty else { return [] }
        return [ShortcutGroup(title: appLabel, items: items)]
    }

    /// Parses Zed `keymap.json` (JSONC) into shortcut groups.
    static func parseZedKeymap(_ text: String) -> [ShortcutGroup] {
        let cleaned = stripJSONC(text)
        guard let data = cleaned.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let blocks = raw as? [[String: Any]] else {
            return []
        }

        let appLabel = "Zed"
        let source = ShortcutSource.localKeymap(appLabel: appLabel)
        var items: [ShortcutItem] = []

        for block in blocks {
            guard let bindings = block["bindings"] as? [String: Any] else {
                continue
            }
            let context = (block["context"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let path = (context?.isEmpty == false) ? [appLabel, context!] : [appLabel]

            for (rawKey, rawAction) in bindings.sorted(by: { $0.key < $1.key }) {
                if rawAction is NSNull {
                    continue
                }
                let actionName: String?
                if let str = rawAction as? String {
                    actionName = str
                } else if let arr = rawAction as? [Any], let first = arr.first as? String {
                    actionName = first
                } else {
                    actionName = nil
                }

                guard let title = actionName?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !title.isEmpty else {
                    continue
                }

                let stepStrings = rawKey
                    .split(whereSeparator: \.isWhitespace)
                    .map(String.init)
                let steps = stepStrings.compactMap { parseComboStep($0, separator: "-") }
                guard !steps.isEmpty, steps.count == stepStrings.count else {
                    continue
                }

                items.append(makeItem(title: title, path: path, steps: steps, source: source))
            }
        }

        guard !items.isEmpty else { return [] }
        return [ShortcutGroup(title: appLabel, items: items)]
    }

    /// Parses Ghostty configuration `keybind = <combo>=<action>` lines into shortcut groups.
    static func parseGhosttyConfig(_ text: String) -> [ShortcutGroup] {
        let appLabel = "Ghostty"
        let source = ShortcutSource.localKeymap(appLabel: appLabel)
        var items: [ShortcutItem] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else {
                continue
            }
            guard let firstEq = line.firstIndex(of: "=") else {
                continue
            }
            let key = line[..<firstEq].trimmingCharacters(in: .whitespacesAndNewlines)
            guard key == "keybind" else {
                continue
            }

            let rhs = line[line.index(after: firstEq)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let actionEq = rhs.firstIndex(of: "=") else {
                continue
            }
            var comboPart = String(rhs[..<actionEq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let action = String(rhs[rhs.index(after: actionEq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !comboPart.isEmpty, !action.isEmpty else {
                continue
            }
            let lowerAction = action.lowercased()
            guard lowerAction != "unbind", lowerAction != "ignore" else {
                continue
            }

            comboPart = stripGhosttyPrefixes(comboPart)
            guard !comboPart.isEmpty else {
                continue
            }

            let stepStrings = comboPart
                .split(separator: ">", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let steps = stepStrings.compactMap { parseComboStep($0, separator: "+") }
            guard !steps.isEmpty, steps.count == stepStrings.count else {
                continue
            }

            items.append(makeItem(title: action, path: [appLabel], steps: steps, source: source))
        }

        guard !items.isEmpty else { return [] }
        return [ShortcutGroup(title: appLabel, items: items)]
    }

    /// Parses a JetBrains keymap XML document into shortcut groups.
    static func parseJetBrainsKeymap(_ data: Data) -> [ShortcutGroup] {
        guard !data.isEmpty else { return [] }

        let delegate = JetBrainsKeymapParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.entries.isEmpty else {
            return []
        }

        let appLabel = "JetBrains"
        let groupTitle: String
        if let name = delegate.keymapName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            groupTitle = "\(appLabel) · \(name)"
        } else {
            groupTitle = appLabel
        }
        let source = ShortcutSource.localKeymap(appLabel: appLabel)

        var items: [ShortcutItem] = []
        for entry in delegate.entries {
            guard let firstStep = parseComboStep(entry.firstKeystroke, separator: " ") else {
                continue
            }
            var steps = [firstStep]
            if let secondRaw = entry.secondKeystroke, !secondRaw.isEmpty {
                guard let secondStep = parseComboStep(secondRaw, separator: " ") else {
                    continue
                }
                steps.append(secondStep)
            }
            items.append(makeItem(title: entry.actionID, path: [groupTitle], steps: steps, source: source))
        }

        guard !items.isEmpty else { return [] }
        return [ShortcutGroup(title: groupTitle, items: items)]
    }

    /// Parses a `.keyclu` JSON extension file for a specific bundle identifier.
    static func parseKeyCluExtension(_ data: Data, bundleID: String) -> [ShortcutGroup] {
        guard !bundleID.isEmpty,
              let raw = try? JSONSerialization.jsonObject(with: data),
              let root = raw as? [String: Any],
              let appSections = root[bundleID] as? [String: Any] else {
            return []
        }

        var groups: [ShortcutGroup] = []
        for (rawGroupTitle, rawEntries) in appSections.sorted(by: { $0.key < $1.key }) {
            let groupTitle = rawGroupTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !groupTitle.isEmpty, let entries = rawEntries as? [Any] else {
                continue
            }

            var items: [ShortcutItem] = []
            for rawEntry in entries {
                guard let tuple = rawEntry as? [Any],
                      tuple.count >= 3,
                      let rawName = tuple[0] as? String else {
                    continue
                }

                let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }

                guard let modifiers = parseKeyCluModifiers(tuple[1]),
                      let keyLabel = parseKeyCluKey(tuple[2]) else {
                    continue
                }

                let shortcut = modifiers.symbolString + keyLabel
                items.append(
                    ShortcutItem(
                        title: name,
                        path: [groupTitle],
                        shortcut: shortcut,
                        modifiers: modifiers,
                        keyLabel: keyLabel,
                        source: .customExtension
                    )
                )
            }

            if !items.isEmpty {
                groups.append(ShortcutGroup(title: groupTitle, items: items))
            }
        }

        return groups
    }

    private static func parseKeyCluModifiers(_ raw: Any) -> ShortcutModifiers? {
        let tokens: [String]
        if let array = raw as? [String] {
            tokens = array
        } else if let str = raw as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            tokens = trimmed.isEmpty
                ? []
                : trimmed.split(separator: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            return nil
        }

        var modifiers: ShortcutModifiers = []
        for token in tokens where !token.isEmpty {
            guard let mod = parseModifierToken(token) else {
                return nil
            }
            modifiers.insert(mod)
        }
        return modifiers
    }

    private static func parseKeyCluKey(_ raw: Any) -> String? {
        if let str = raw as? String {
            return normalizeKeyToken(str)
        }
        if let num = raw as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() {
            let code = num.intValue
            guard code >= 0 else { return nil }
            let label = HotKeyConfig.keyLabel(for: UInt32(code))
            return label.hasPrefix("Key(") ? nil : label
        }
        return nil
    }

    private func loadSyncState(from url: URL) -> KeyCluSyncState {
        if let cached = syncLock.withLock({ $0 }) {
            return cached
        }
        let loaded: KeyCluSyncState
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(KeyCluSyncState.self, from: data) {
            loaded = decoded
        } else {
            loaded = KeyCluSyncState()
        }
        syncLock.withLock { $0 = loaded }
        return loaded
    }

    private func markBundleChecked(_ bundleID: String, syncFileURL: URL) {
        let updated = syncLock.withLock { state -> KeyCluSyncState in
            var next = state ?? KeyCluSyncState()
            next.checkedBundleIDs.insert(bundleID)
            state = next
            return next
        }
        do {
            let dir = syncFileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(updated)
            try data.write(to: syncFileURL, options: .atomic)
        } catch {
            // Non-fatal: will retry on next launch if write fails.
        }
    }

    private func fetchRemoteKeyCluIndex() async -> (index: [String: Data], isComplete: Bool)? {
        if let cached = remoteIndexLock.withLock({ $0 }) {
            return (cached, true)
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        var treeRequest = URLRequest(url: Self.keyCluTreeAPIURL)
        treeRequest.setValue("KeyLens", forHTTPHeaderField: "User-Agent")

        guard let (treeData, treeResponse) = try? await session.data(for: treeRequest),
              (treeResponse as? HTTPURLResponse)?.statusCode == 200,
              let treeJSON = try? JSONSerialization.jsonObject(with: treeData) as? [String: Any],
              let entries = treeJSON["tree"] as? [[String: Any]] else {
            return nil
        }

        let paths = entries.compactMap { entry -> String? in
            guard let path = entry["path"] as? String, path.hasSuffix(".keyclu") else { return nil }
            return path
        }

        var index: [String: Data] = [:]
        var isComplete = true
        for path in paths {
            guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: Self.keyCluRawBaseURL + encoded),
                  let (fileData, fileResponse) = try? await session.data(from: url),
                  (fileResponse as? HTTPURLResponse)?.statusCode == 200 else {
                isComplete = false
                continue
            }
            guard let root = try? JSONSerialization.jsonObject(with: fileData) as? [String: Any] else {
                continue
            }
            for bundleID in root.keys where !bundleID.isEmpty {
                index[bundleID] = fileData
            }
        }

        let finalIndex = index
        if isComplete {
            remoteIndexLock.withLock { $0 = finalIndex }
        }
        return (finalIndex, isComplete)
    }

    private static func sanitizedFilename(_ bundleID: String) -> String {
        bundleID.replacingOccurrences(of: "/", with: "_")
    }

    // MARK: - Caching & File Discovery

    private func loadTextFile(
        url: URL,
        scope: String,
        parse: (String) -> [ShortcutGroup]
    ) -> [ShortcutGroup] {
        loadCached(url: url, scope: scope) { data in
            guard let text = String(data: data, encoding: .utf8) else {
                return []
            }
            return parse(text)
        }
    }

    private func loadCached(
        url: URL,
        scope: String,
        parse: (Data) -> [ShortcutGroup]
    ) -> [ShortcutGroup] {
        let key = CacheKey(path: url.path, scope: scope)
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
        guard values?.isRegularFile == true else {
            cache.withLock { _ = $0.removeValue(forKey: key) }
            return []
        }

        if let mtime = values?.contentModificationDate,
           let cached = cache.withLock({ $0[key] }),
           cached.modificationDate == mtime {
            return cached.groups
        }

        guard let data = try? Data(contentsOf: url) else {
            return []
        }
        let groups = parse(data)
        if let mtime = values?.contentModificationDate {
            cache.withLock { $0[key] = CacheEntry(modificationDate: mtime, groups: groups) }
        }
        return groups
    }

    private static func jetBrainsKeymapURLs(forBundleID bundleID: String, homeDirectory: URL) -> [URL] {
        let rootURL = homeDirectory.appendingPathComponent("Library/Application Support/JetBrains")
        let fm = FileManager.default
        guard let productDirs = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let productHints = jetBrainsProductHints(forBundleID: bundleID)
        var matchedDirs: [(url: URL, xmlFiles: [URL], latestMtime: Date)] = []

        for dir in productDirs {
            let lowerName = dir.lastPathComponent.lowercased()
            guard productHints.contains(where: { lowerName.hasPrefix($0) }) else {
                continue
            }

            let keymapsDir = dir.appendingPathComponent("keymaps")
            guard let contents = try? fm.contentsOfDirectory(
                at: keymapsDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            let xmlFiles = contents
                .filter { $0.pathExtension.lowercased() == "xml" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !xmlFiles.isEmpty else { continue }

            let latestMtime = xmlFiles
                .compactMap { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }
                .max() ?? .distantPast

            matchedDirs.append((url: dir, xmlFiles: xmlFiles, latestMtime: latestMtime))
        }

        guard let newest = matchedDirs.max(by: { lhs, rhs in
            if lhs.latestMtime != rhs.latestMtime {
                return lhs.latestMtime < rhs.latestMtime
            }
            return lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) == .orderedAscending
        }) else {
            return []
        }
        return newest.xmlFiles
    }

    private static func jetBrainsProductHints(forBundleID bundleID: String) -> [String] {
        let suffix = String(bundleID.dropFirst("com.jetbrains.".count)).lowercased()
        switch suffix {
        case "intellij.ce", "intellij-ce":
            return ["ideaic", "intellijidea"]
        case "intellij":
            return ["intellijidea", "ideaic"]
        case "pycharm.ce", "pycharm-ce":
            return ["pycharmce", "pycharm"]
        default:
            let head = suffix.split(separator: ".").first.map(String.init) ?? suffix
            return head.isEmpty ? [] : [head]
        }
    }

    private static func keyCluExtensionURLs(homeDirectory: URL) -> [URL] {
        let dir = extensionsDirectoryURL(homeDirectory: homeDirectory)
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return contents
            .filter { $0.pathExtension.lowercased() == "keyclu" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: - JSONC & Key Normalization Helpers

    /// Strips `//` and `/* */` comments and trailing commas while preserving string literals.
    private static func stripJSONC(_ text: String) -> String {
        let chars = Array(text)
        var withoutComments: [Character] = []
        withoutComments.reserveCapacity(chars.count)

        var i = 0
        var inString = false
        while i < chars.count {
            let ch = chars[i]
            if inString {
                withoutComments.append(ch)
                if ch == "\\", i + 1 < chars.count {
                    withoutComments.append(chars[i + 1])
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inString = true
                withoutComments.append(ch)
                i += 1
                continue
            }

            if ch == "/", i + 1 < chars.count {
                let next = chars[i + 1]
                if next == "/" {
                    i += 2
                    while i < chars.count, !chars[i].isNewline {
                        i += 1
                    }
                    continue
                }
                if next == "*" {
                    i += 2
                    while i + 1 < chars.count, !(chars[i] == "*" && chars[i + 1] == "/") {
                        i += 1
                    }
                    if i + 1 < chars.count {
                        i += 2
                    } else {
                        i = chars.count
                    }
                    continue
                }
            }

            withoutComments.append(ch)
            i += 1
        }

        // Pass 2: remove trailing commas before `]` or `}` outside string literals.
        var result: [Character] = []
        result.reserveCapacity(withoutComments.count)
        i = 0
        inString = false
        while i < withoutComments.count {
            let ch = withoutComments[i]
            if inString {
                result.append(ch)
                if ch == "\\", i + 1 < withoutComments.count {
                    result.append(withoutComments[i + 1])
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inString = true
                result.append(ch)
                i += 1
                continue
            }

            if ch == "," {
                var lookahead = i + 1
                while lookahead < withoutComments.count, withoutComments[lookahead].isWhitespace {
                    lookahead += 1
                }
                if lookahead < withoutComments.count,
                   withoutComments[lookahead] == "]" || withoutComments[lookahead] == "}" {
                    i += 1
                    continue
                }
            }

            result.append(ch)
            i += 1
        }

        return String(result)
    }

    private static func stripGhosttyPrefixes(_ combo: String) -> String {
        var current = combo
        var matched = true
        while matched {
            matched = false
            let lower = current.lowercased()
            for prefix in ghosttyPrefixes where lower.hasPrefix(prefix) {
                current = String(current.dropFirst(prefix.count))
                matched = true
                break
            }
        }
        return current
    }

    private static func parseComboStep(_ step: String, separator: Character) -> NormalizedStep? {
        let tokens = splitStepTokens(step, separator: separator)
        guard !tokens.isEmpty else { return nil }

        var modifiers: ShortcutModifiers = []
        for token in tokens.dropLast() {
            guard let mod = parseModifierToken(token) else {
                return nil
            }
            modifiers.insert(mod)
        }

        guard let rawKey = tokens.last,
              parseModifierToken(rawKey) == nil,
              let keyLabel = normalizeKeyToken(rawKey) else {
            return nil
        }

        return NormalizedStep(
            shortcut: modifiers.symbolString + keyLabel,
            modifiers: modifiers,
            keyLabel: keyLabel
        )
    }

    private static func splitStepTokens(_ step: String, separator: Character) -> [String] {
        let trimmed = step.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if separator == " " {
            return trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        }

        var tokens: [String] = []
        var current = ""
        let chars = Array(trimmed)
        for index in chars.indices {
            let ch = chars[index]
            if ch == separator {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                } else if index == chars.count - 1 {
                    tokens.append(String(separator))
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        } else if tokens.isEmpty {
            tokens.append(String(separator))
        }
        return tokens
    }

    private static func parseModifierToken(_ token: String) -> ShortcutModifiers? {
        switch token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "cmd", "command", "meta", "super", "⌘":
            return .command
        case "ctrl", "control", "⌃":
            return .control
        case "alt", "opt", "option", "⌥":
            return .option
        case "shift", "⇧":
            return .shift
        default:
            return nil
        }
    }

    private static func normalizeKeyToken(_ token: String) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        if let mapped = keyNameMap[lower] {
            return mapped
        }

        if lower.hasPrefix("f"),
           let num = Int(lower.dropFirst()),
           (1...19).contains(num) {
            return "F\(num)"
        }

        if trimmed.count == 1 {
            return trimmed.uppercased()
        }

        return trimmed.uppercased()
    }

    private static func makeItem(
        title: String,
        path: [String],
        steps: [NormalizedStep],
        source: ShortcutSource
    ) -> ShortcutItem {
        if steps.count == 1, let single = steps.first {
            return ShortcutItem(
                title: title,
                path: path,
                shortcut: single.shortcut,
                modifiers: single.modifiers,
                keyLabel: single.keyLabel,
                source: source
            )
        }

        let combined = steps.map(\.shortcut).joined(separator: " ")
        return ShortcutItem(
            title: title,
            path: path,
            shortcut: combined,
            modifiers: steps[0].modifiers,
            keyLabel: combined,
            source: source
        )
    }
}

nonisolated private final class JetBrainsKeymapParserDelegate: NSObject, XMLParserDelegate {
    struct Entry {
        let actionID: String
        let firstKeystroke: String
        let secondKeystroke: String?
    }

    private(set) var keymapName: String?
    private(set) var entries: [Entry] = []
    private var currentActionID: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "keymap":
            if let name = attributeDict["name"], !name.isEmpty {
                keymapName = name
            }
        case "action":
            let id = attributeDict["id"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            currentActionID = (id?.isEmpty == false) ? id : nil
        case "keyboard-shortcut":
            guard let actionID = currentActionID,
                  attributeDict["remove"]?.lowercased() != "true",
                  let first = attributeDict["first-keystroke"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !first.isEmpty else {
                return
            }
            let second = attributeDict["second-keystroke"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            entries.append(
                Entry(
                    actionID: actionID,
                    firstKeystroke: first,
                    secondKeystroke: (second?.isEmpty == false) ? second : nil
                )
            )
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "action" {
            currentActionID = nil
        }
    }
}
