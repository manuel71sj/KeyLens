# KeyLens

현재 활성화된 macOS 앱의 단축키를 글로벌 단축키 하나로 HUD에 표시하고, 검색·필터·실행·학습까지 한 번에 처리하는 macOS 전용 네이티브 메뉴바 상주 앱입니다.

- **메뉴바 상주 (`LSUIElement = true`)**: Dock에 표시되지 않으며 외부 패키지 의존성 없이 SwiftUI + AppKit(`NSPanel`)으로 동작
- **글로벌 단축키 호출 및 설정**: 기본 `⌘⇧/`로 HUD 토글·검색창 자동 포커스, 메뉴바 **설정...**에서 단축키 변경 및 로그인 시 자동 실행(`SMAppService`) 지원
- **AX 메뉴바 실시간 수집 + PID 캐시**: macOS Accessibility API(`AXUIElement`)로 활성 앱 메뉴바 단축키와 활성 상태(`AXEnabled`)를 수집하며, PID 스냅샷 캐시·백그라운드 비동기 갱신으로 대형 앱 지연을 최소화
- **고속 검색·필터**: 메뉴 이름·하위 경로·한글 초성(`ㅅㅌ`)·영문 약어/퍼지(`nt`)·단축키 기호(`⌘T`)·영문 별칭(`cmd w`, `opt s`) 검색, `지금 가능` 토글, 수정키(`⌃⌥⇧⌘`) 필터 칩 제공
- **키보드 실행 및 근육 기억 코치**: `↑`/`↓` 이동 후 `↩`으로 `AXPress` 즉시 실행, 실행 직후 1.2초 클릭 투과 토스트로 단축키를 환기하고 자주 찾은 항목·핀 고정 항목을 상단에 고정 (우클릭으로 외운 단축키 숨기기·복원 지원)
- **macOS 시스템 충돌 인라인 배지**: `com.apple.symbolichotkeys`를 읽기 전용으로 대조해 Spotlight·입력 소스 전환 등과 겹치는 항목에 충돌 배지 표시
- **개발자 도구 로컬 키맵 및 `.keyclu` 병합**: VS Code·Cursor(`keybindings.json`), Zed(`keymap.json`), Ghostty(`config`), JetBrains IDE(`keymaps/*.xml`), `~/Library/Application Support/KeyLens/extensions/*.keyclu`를 `mtime` 캐싱으로 자동 병합
- **미니 키보드 빈자리 뷰 & Markdown 복사**: 수정키별 점유·시스템 충돌·빈 키 시각화 및 키 역조회, 검색창 미선택 상태에서 `⌘C`로 현재 필터 결과를 Markdown 표로 복사

## 요구 환경

- **실행**: macOS 14 (Sonoma) 이상
- **소스 빌드**: Swift 6.2 이상 (Xcode 또는 Command Line Tools)

## 빌드 및 실행 방법

### 1. `.app` 번들 빌드 및 실행

```bash
# 디버그 빌드
./scripts/build-app.sh
open build/KeyLens.app

# 릴리스 빌드
./scripts/build-app.sh release
```

빌드가 완료되면 `build/KeyLens.app` 번들이 생성되며, 실행 시 상단 메뉴바에 돋보기+`⌘` 아이콘이 표시됩니다.

### 2. `/Applications`에 설치해 실행

```bash
cp -R build/KeyLens.app /Applications/
open /Applications/KeyLens.app
```

## macOS 격리(Quarantine) 해제 방법

`KeyLens.app`은 Apple 공증(Notarization) 없이 ad-hoc 서명으로 빌드됩니다. 다른 Mac으로 복사하거나 압축 해제·다운로드 후 실행할 때 **"확인되지 않은 개발자"** 또는 **"손상되어 열 수 없음"** 경고가 표시되면 격리 속성(`com.apple.quarantine`)을 해제한 뒤 실행하세요.

### 방법 1: 터미널에서 격리 속성 제거 (권장)

```bash
# /Applications에 설치한 경우
xattr -dr com.apple.quarantine /Applications/KeyLens.app

# 저장소 build 폴더에서 직접 실행하는 경우
xattr -dr com.apple.quarantine build/KeyLens.app
```

격리 속성이 제거되었는지 확인하려면 아래 명령을 실행합니다(출력이 없거나 `com.apple.quarantine`이 보이지 않으면 정상):

```bash
xattr -l /Applications/KeyLens.app
```

### 방법 2: 시스템 설정에서 허용

1. `KeyLens.app`을 실행해 차단 경고가 한 번 표시되게 합니다.
2. **시스템 설정 → 개인정보 보호 및 보안**으로 이동합니다.
3. 하단 보안 영역의 `KeyLens` 차단 안내 옆 **확인 없이 열기**를 클릭한 뒤 다시 실행합니다.

## 손쉬운 사용(Accessibility) 권한 설정

KeyLens는 현재 활성 앱의 메뉴바를 읽고 항목을 실행하기 위해 macOS **손쉬운 사용** 권한이 필요합니다. (입력 모니터링 등 추가 권한은 요구하지 않습니다.)

1. 아무 앱에서 `⌘⇧/`(또는 설정한 단축키)를 눌러 KeyLens HUD를 엽니다.
2. 권한 안내 화면에서 **손쉬운 사용 설정 열기** 버튼을 클릭합니다.
3. **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 `KeyLens`를 허용합니다. 목록에 없으면 `+` 버튼으로 `KeyLens.app`을 추가합니다.

> 로컬에서 `./scripts/build-app.sh`로 앱을 다시 빌드하면 ad-hoc 코드 서명 해시가 바뀌어 macOS가 기존 권한을 무효로 볼 수 있습니다. 재빌드 후 권한 안내 화면이 다시 나타나면 손쉬운 사용 목록에서 기존 `KeyLens` 항목을 `-`로 제거한 뒤 새로 추가해 주세요.

## 사용 방법

- **HUD 열기 / 닫기**: `⌘⇧/` (또는 상단 메뉴바 아이콘 → **HUD 열기**)
- **빠른 검색 및 필터**: HUD가 열리면 검색창에 자동으로 포커스됩니다.
  - 메뉴 이름·하위 경로: 예) `새로운 탭`, `close window`, `텍스트 크기 확대`
  - 한글 초성·영문 약어: 예) `ㅅㅌ`, `ㅅㄹ`, `nt`, `rct`
  - 단축키 기호·영문 별칭: 예) `⌘T`, `⌘+`, `cmd w`, `shift cmd`, `opt s`, `ctrl cmd f`
  - 상단 필터 바: **지금 가능**(`AXEnabled` 활성 항목만 보기), 수정키 칩(`⌃` `⌥` `⇧` `⌘`), **빈자리 뷰**(미니 ANSI 키보드 점유·충돌·빈 키 시각화 및 키 역조회)
- **키보드 실행 및 학습**:
  - `↑` / `↓`: 항목 선택 이동
  - `↩`: 선택한 메뉴 항목 즉시 실행(`AXPress`) 및 닫힘 직후 1.2초 근육 기억 코치 토스트 표시
  - 항목 우클릭: **핀 고정 / 핀 해제**, **이 단축키 숨기기 / 숨김 해제** (사용자 상태는 `~/Library/Application Support/KeyLens/state.json`에 로컬 저장)
- **Markdown 표 복사**: 검색창에 드래그 선택된 텍스트가 없을 때 `⌘C`를 누르면 현재 필터링된 단축키 목록을 Markdown 표로 복사
- **설정 및 종료**: 상단 메뉴바 아이콘 → **설정...**(호출 단축키 변경·로그인 시 자동 실행) / **종료**
- **닫기**: `Esc`, 호출 단축키, 또는 HUD 바깥 영역 클릭

### 개발자 도구 로컬 키맵 및 확장 파일

메뉴바에 단축키가 노출되지 않는 아래 도구는 해당 앱이 활성화된 상태에서 로컬 설정 파일을 읽기 전용으로 자동 병합합니다.

- **VS Code / VS Code Insiders**: `~/Library/Application Support/{Code,Code - Insiders}/User/keybindings.json`
- **Cursor**: `~/Library/Application Support/Cursor/User/keybindings.json`
- **Zed**: `~/.config/zed/keymap.json`
- **Ghostty**: `~/.config/ghostty/config`, `~/Library/Application Support/com.mitchellh.ghostty/config`
- **JetBrains IDE**: `~/Library/Application Support/JetBrains/<제품>/keymaps/*.xml`
- **KeyClu 호환 확장**: `~/Library/Application Support/KeyLens/extensions/*.keyclu`

> 위 경로에 없는 앱의 내부 전용 키맵(예: 일부 웹 앱 단축키)은 수집 대상에 포함되지 않으며, `.keyclu` 확장 파일로 직접 보완할 수 있습니다.

## 개발 및 테스트

```bash
swift build
swift test
```

## 라이선스

[MIT License](LICENSE)
