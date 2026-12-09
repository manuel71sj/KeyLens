import AppKit
import SwiftUI

struct HUDView: View {
    @Bindable var state: HUDState
    var onTogglePin: ((ShortcutItem) -> Void)?
    var onToggleHide: ((ShortcutItem) -> Void)?
    var onUnhideAll: (() -> Void)?
    var onEditKeyClu: (() -> Void)?
    @FocusState private var isSearchFocused: Bool

    private let gridColumns = [
        GridItem(.flexible(), spacing: 20, alignment: .top),
        GridItem(.flexible(), spacing: 20, alignment: .top),
    ]

    var body: some View {
        let filteredGroups = state.filteredGroups
        let filteredCount = filteredGroups.reduce(0) { $0 + $1.items.count }

        VStack(spacing: 0) {
            headerView(filteredCount: filteredCount)

            if state.isAccessibilityTrusted {
                Divider()
                filterBarView
                if state.showKeyboardMap {
                    Divider()
                    KeyboardMapView(state: state)
                }
            }

            Divider()

            if state.isAccessibilityTrusted {
                contentView(filteredGroups: filteredGroups)
            } else {
                permissionPromptView
            }

            Divider()

            footerView
        }
        .frame(width: 760, height: 480)
        .onChange(of: state.focusToken) {
            if state.isAccessibilityTrusted {
                isSearchFocused = true
            }
        }
        .onChange(of: state.searchText) {
            state.syncSelection()
        }
        .onChange(of: state.availableOnly) {
            state.syncSelection()
        }
        .onChange(of: state.requiredModifiers) {
            state.syncSelection()
        }
        .onChange(of: state.showHiddenItems) {
            state.syncSelection()
        }
    }

    private func headerView(filteredCount: Int) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                if let icon = state.targetAppIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "app")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }

                Text(state.targetAppName.isEmpty ? "KeyLens" : state.targetAppName)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)

                if state.isAccessibilityTrusted {
                    Text(countBadgeText(filteredCount: filteredCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            if state.isAccessibilityTrusted {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("메뉴 이름 또는 단축키 검색 (예: 탭, ⌘T, cmd w)", text: $state.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .focused($isSearchFocused)

                    if !state.searchText.isEmpty {
                        Button {
                            state.searchText = ""
                            isSearchFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var filterBarView: some View {
        HStack(spacing: 8) {
            Button {
                state.availableOnly.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: state.availableOnly ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11))
                    Text("지금 가능")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    state.availableOnly ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            state.availableOnly ? Color.accentColor.opacity(0.6) : Color.clear,
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)

            Divider()
                .frame(height: 14)

            HStack(spacing: 6) {
                ForEach(ShortcutModifiers.orderedChips, id: \.symbol) { chip in
                    let isSelected = state.requiredModifiers.contains(chip.modifier)
                    Button {
                        if isSelected {
                            state.requiredModifiers.remove(chip.modifier)
                        } else {
                            state.requiredModifiers.insert(chip.modifier)
                        }
                    } label: {
                        Text(chip.symbol)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .frame(width: 26, height: 22)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 5)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(
                                        isSelected ? Color.accentColor.opacity(0.65) : Color.clear,
                                        lineWidth: 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .help(chip.label)
                }
            }

            if !state.requiredModifiers.isEmpty {
                Button("초기화") {
                    state.requiredModifiers = []
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if !state.targetRawBundleID.isEmpty {
                Button {
                    onEditKeyClu?()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 11))
                        Text("확장 편집")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("현재 앱의 .keyclu 확장 파일을 만들거나 편집합니다.")
            }

            Button {
                state.showKeyboardMap.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 11))
                    Text("빈자리 뷰")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    state.showKeyboardMap ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            state.showKeyboardMap ? Color.accentColor.opacity(0.6) : Color.clear,
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)

            if !state.hiddenKeys.isEmpty {
                Button {
                    state.showHiddenItems.toggle()
                } label: {
                    Text(state.showHiddenItems ? "숨김 가리기" : "숨김 \(state.hiddenKeys.count)개 보기")
                        .font(.caption)
                        .foregroundStyle(state.showHiddenItems ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)

                if state.showHiddenItems {
                    Button("모두 복원") {
                        onUnhideAll?()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func countBadgeText(filteredCount: Int) -> String {
        let trimmed = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasActiveFilter = !trimmed.isEmpty
            || state.availableOnly
            || !state.requiredModifiers.isEmpty
            || (!state.showHiddenItems && !state.hiddenKeys.isEmpty)
        if !hasActiveFilter {
            return "단축키 \(state.totalShortcutCount)개"
        }
        return "\(filteredCount) / \(state.totalShortcutCount)"
    }

    @ViewBuilder
    private func contentView(filteredGroups: [ShortcutGroup]) -> some View {
        if state.isLoading && state.shortcutGroups.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("단축키 불러오는 중...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        } else if state.shortcutGroups.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "command")
                    .font(.system(size: 24))
                    .foregroundStyle(.tertiary)
                Text(
                    state.targetAppName.isEmpty
                        ? "단축키를 읽어올 활성 앱이 없습니다."
                        : "수집된 메뉴 단축키가 없습니다."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if !state.targetRawBundleID.isEmpty {
                    Button(".keyclu 확장 파일 만들기") {
                        onEditKeyClu?()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        } else if filteredGroups.isEmpty {
            let trimmed = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let emptyMessage = trimmed.isEmpty
                ? "현재 필터 조건에 일치하는 단축키가 없습니다."
                : "'\(trimmed)'에 일치하는 단축키가 없습니다."
            emptyStateView(
                symbol: "magnifyingglass",
                message: emptyMessage
            )
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if state.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            highlightedStripView
                        }
                        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 20) {
                            ForEach(filteredGroups) { group in
                                categorySection(group)
                            }
                        }
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: state.selectedItemID) { _, newID in
                    if let newID {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var highlightedStripView: some View {
        let pinned = state.pinnedItems
        let frequent = state.frequentItems
        if !pinned.isEmpty || !frequent.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("고정 · 자주 찾은 단축키")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pinned) { item in
                            highlightChip(item, symbol: "pin.fill")
                        }
                        ForEach(frequent) { item in
                            highlightChip(item, symbol: "flame.fill")
                        }
                    }
                }
            }
        }
    }

    private func highlightChip(_ item: ShortcutItem, symbol: String) -> some View {
        let isSelected = state.selectedItemID == item.id
        return Button {
            state.selectedItemID = item.id
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
                Text(item.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Text(item.shortcut)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                isSelected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: 6)
            )
        }
        .buttonStyle(.plain)
    }

    private func categorySection(_ group: ShortcutGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(group.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                sourceBadge(for: group.source)
            }

            Divider()

            ForEach(group.items) { item in
                let isSelected = state.selectedItemID == item.id
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 13))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if !item.submenuPath.isEmpty {
                            Text(item.submenuPath)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer(minLength: 8)

                    if let conflict = item.conflictDescription {
                        HStack(spacing: 3) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9))
                            Text(conflict)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.orange.opacity(0.14), in: Capsule())
                        .help("macOS 시스템 단축키(\(conflict))와 충돌합니다.")
                    }

                    Text(item.shortcut)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isSelected ? Color.accentColor.opacity(0.5) : Color.clear,
                            lineWidth: 1
                        )
                )
                .opacity(item.isEnabled ? 1.0 : 0.45)
                .id(item.id)
                .contentShape(Rectangle())
                .onTapGesture {
                    state.selectedItemID = item.id
                }
                .contextMenu {
                    let isPinned = state.pinnedKeys.contains(item.stableKey)
                    let isHidden = state.hiddenKeys.contains(item.stableKey)
                    Button(isPinned ? "핀 해제" : "핀 고정") {
                        onTogglePin?(item)
                    }
                    Button(isHidden ? "숨김 해제" : "이 단축키 숨기기") {
                        onToggleHide?(item)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func sourceBadge(for source: ShortcutSource) -> some View {
        switch source {
        case .menuBar:
            EmptyView()
        case .localKeymap:
            Text("로컬 키맵")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.blue)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.blue.opacity(0.14), in: Capsule())
        case .customExtension:
            Text("확장")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.purple)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.purple.opacity(0.14), in: Capsule())
        }
    }

    private func emptyStateView(symbol: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var permissionPromptView: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("손쉬운 사용 권한이 필요합니다")
                .font(.headline)
            Text("시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 KeyLens를 허용해 주세요. 목록에 없으면 + 버튼으로 추가할 수 있습니다.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Button("손쉬운 사용 설정 열기") {
                MenuShortcutReader.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var footerView: some View {
        HStack {
            Text("↑↓ 이동 · ↩ 실행 · ⌘C 표 복사 · Esc · \(state.hotKeyDisplay) · 외부 클릭으로 닫기")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if let copyFeedback = state.copyFeedbackMessage {
                Text(copyFeedback)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            } else if state.isRefreshing && !state.shortcutGroups.isEmpty {
                Text("갱신 중…")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
