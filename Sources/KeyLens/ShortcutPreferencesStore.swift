import Foundation
import os

private struct AppShortcutPreferences: Codable {
    var hiddenKeys: Set<String> = []
    var pinnedKeys: [String] = []
    var executionCounts: [String: Int] = [:]
}

private struct PersistedPreferencesFile: Codable {
    var apps: [String: AppShortcutPreferences] = [:]
}

/// Persists per-app hidden/pinned shortcuts and execution counts in Application Support.
final class ShortcutPreferencesStore {
    private static let logger = Logger(subsystem: "com.manuel71.KeyLens", category: "Preferences")

    private let fileURL: URL
    private var state: PersistedPreferencesFile

    init(fileURL: URL = ShortcutPreferencesStore.defaultFileURL) {
        self.fileURL = fileURL
        self.state = Self.load(from: fileURL)
    }

    static var defaultFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/KeyLens/state.json")
    }

    func hiddenKeys(for bundleID: String) -> Set<String> {
        guard !bundleID.isEmpty else { return [] }
        return state.apps[bundleID]?.hiddenKeys ?? []
    }

    func pinnedKeys(for bundleID: String) -> [String] {
        guard !bundleID.isEmpty else { return [] }
        return state.apps[bundleID]?.pinnedKeys ?? []
    }

    func frequentKeys(for bundleID: String, limit: Int = 3, minCount: Int = 2) -> [String] {
        guard !bundleID.isEmpty, let prefs = state.apps[bundleID] else { return [] }
        let pinnedSet = Set(prefs.pinnedKeys)
        return prefs.executionCounts
            .filter { key, count in
                count >= minCount && !prefs.hiddenKeys.contains(key) && !pinnedSet.contains(key)
            }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(limit)
            .map(\.key)
    }

    func recordExecution(stableKey: String, bundleID: String) {
        guard !bundleID.isEmpty else { return }
        var prefs = state.apps[bundleID] ?? AppShortcutPreferences()
        prefs.executionCounts[stableKey, default: 0] += 1
        state.apps[bundleID] = prefs
        save()
    }

    func togglePin(stableKey: String, bundleID: String) {
        guard !bundleID.isEmpty else { return }
        var prefs = state.apps[bundleID] ?? AppShortcutPreferences()
        if let index = prefs.pinnedKeys.firstIndex(of: stableKey) {
            prefs.pinnedKeys.remove(at: index)
        } else {
            prefs.pinnedKeys.append(stableKey)
            prefs.hiddenKeys.remove(stableKey)
        }
        state.apps[bundleID] = prefs
        save()
    }

    func toggleHide(stableKey: String, bundleID: String) {
        guard !bundleID.isEmpty else { return }
        var prefs = state.apps[bundleID] ?? AppShortcutPreferences()
        if prefs.hiddenKeys.contains(stableKey) {
            prefs.hiddenKeys.remove(stableKey)
        } else {
            prefs.hiddenKeys.insert(stableKey)
            prefs.pinnedKeys.removeAll { $0 == stableKey }
        }
        state.apps[bundleID] = prefs
        save()
    }

    func unhideAll(for bundleID: String) {
        guard !bundleID.isEmpty, var prefs = state.apps[bundleID] else { return }
        prefs.hiddenKeys.removeAll()
        state.apps[bundleID] = prefs
        save()
    }

    private static func load(from url: URL) -> PersistedPreferencesFile {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PersistedPreferencesFile.self, from: data) else {
            return PersistedPreferencesFile()
        }
        return decoded
    }

    private func save() {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error("Failed to save state.json: \(error.localizedDescription, privacy: .public)")
        }
    }
}
