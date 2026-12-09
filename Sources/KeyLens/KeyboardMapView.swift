import SwiftUI

struct KeyboardMapView: View {
    @Bindable var state: HUDState
    @State private var inspectedKey: String?

    private var activeModifiers: ShortcutModifiers {
        state.requiredModifiers.isEmpty ? [.command] : state.requiredModifiers
    }

    var body: some View {
        if state.isLoading && state.shortcutGroups.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("단축키 수집 완료 후 빈자리 뷰를 표시합니다…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))
        } else {
            keyboardContentView
        }
    }

    private var keyboardContentView: some View {
        let slots = KeyboardSlotAnalyzer.analyze(
            groups: state.shortcutGroups,
            modifiers: activeModifiers,
            systemShortcuts: state.systemShortcuts
        )
        let freeCount = slots.values.filter { $0 == .free }.count
        let visibleIDs = Set(state.flatFilteredItems.map(\.id))

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("기준 조합: \(activeModifiers.symbolString)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                Text("빈 키 \(freeCount)개")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                legendDot(color: Color.accentColor.opacity(0.35), label: "점유")
                legendDot(color: Color.orange.opacity(0.45), label: "시스템 충돌")
                legendDot(color: Color.primary.opacity(0.08), label: "빈 키")
            }

            VStack(spacing: 4) {
                ForEach(KeyboardSlotAnalyzer.ansiRows, id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(row, id: \.self) { key in
                            keyCap(key: key, status: slots[key] ?? .free)
                        }
                    }
                }
            }

            if let inspectedKey {
                let matches = KeyboardSlotAnalyzer.reverseLookup(keyLabel: inspectedKey, in: state.shortcutGroups)
                HStack(spacing: 6) {
                    Text("'\(inspectedKey)' 역조회 (\(matches.count)건):")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if matches.isEmpty {
                        Text("할당된 단축키 없음")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(matches) { item in
                                    if visibleIDs.contains(item.id) {
                                        Button {
                                            state.selectedItemID = item.id
                                        } label: {
                                            reverseLookupLabel(item)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        reverseLookupLabel(item)
                                            .opacity(0.6)
                                    }
                                }
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    Button("닫기") {
                        self.inspectedKey = nil
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.03))
    }

    private func keyCap(key: String, status: KeySlotStatus) -> some View {
        let isInspected = inspectedKey == key
        let background: Color
        let tooltip: String
        switch status {
        case .free:
            background = Color.primary.opacity(0.06)
            tooltip = "\(activeModifiers.symbolString)\(key): 비어 있음"
        case .occupied(let items):
            background = Color.accentColor.opacity(0.28)
            tooltip = "\(activeModifiers.symbolString)\(key): \(items.map(\.title).joined(separator: ", "))"
        case .systemConflict(let description, let items):
            background = Color.orange.opacity(0.35)
            let appTitles = items.isEmpty ? "" : " / \(items.map(\.title).joined(separator: ", "))"
            tooltip = "\(activeModifiers.symbolString)\(key): 시스템 충돌(\(description))\(appTitles)"
        }

        return Button {
            inspectedKey = (inspectedKey == key) ? nil : key
        } label: {
            Text(key)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(minWidth: key == "Space" ? 180 : 32, maxWidth: key == "Space" ? 240 : .infinity, minHeight: 24)
                .background(background, in: RoundedRectangle(cornerRadius: 4))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(
                            isInspected ? Color.primary.opacity(0.75) : Color.primary.opacity(0.12),
                            lineWidth: isInspected ? 1.5 : 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }

    private func reverseLookupLabel(_ item: ShortcutItem) -> some View {
        HStack(spacing: 4) {
            Text(item.shortcut)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
            Text(item.title)
                .font(.caption)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
