# KeyLens

현재 활성화된 macOS 앱에서 사용 가능한 메뉴바 단축키를 글로벌 단축키 하나로 HUD에 표시하고, 키워드나 단축키 조합으로 빠르게 찾아보는 macOS 전용 메뉴바 상주 앱입니다.

- Dock에 표시되지 않는 메뉴바 상주 앱 (`LSUIElement = true`)
- 글로벌 단축키(`⌘⇧/`)로 HUD 토글 및 검색창 자동 포커스
- macOS Accessibility API(`AXUIElement`) 기반 활성 앱 메뉴바 단축키 실시간 수집
- 메뉴 이름·하위 경로·단축키 기호(`⌘T`)·영문 별칭(`cmd w`, `shift cmd`) 실시간 필터링 (조회 전용)

## 요구 환경

- **실행**: macOS 14 (Sonoma) 이상
- **소스 빌드**: Swift 6.2 이상 (Xcode 또는 Command Line Tools)

## 빌드 및 실행 방법

### 1. `.app` 번들 빌드 및 실행

```bash
./scripts/build-app.sh
open build/KeyLens.app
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

KeyLens는 현재 활성 앱의 메뉴바를 읽기 위해 macOS **손쉬운 사용** 권한이 필요합니다.

1. 아무 앱에서 `⌘⇧/`를 눌러 KeyLens HUD를 엽니다.
2. 권한 안내 화면에서 **손쉬운 사용 설정 열기** 버튼을 클릭합니다.
3. **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용**에서 `KeyLens`를 허용합니다. 목록에 없으면 `+` 버튼으로 `KeyLens.app`을 추가합니다.

> 로컬에서 `./scripts/build-app.sh`로 앱을 다시 빌드하면 ad-hoc 코드 서명 해시가 바뀌어 macOS가 기존 권한을 무효로 볼 수 있습니다. 재빌드 후 권한 안내 화면이 다시 나타나면 손쉬운 사용 목록에서 기존 `KeyLens` 항목을 `-`로 제거한 뒤 새로 추가해 주세요.

## 사용 방법

- **HUD 열기 / 닫기**: `⌘⇧/` (또는 상단 메뉴바 아이콘 → **HUD 열기 (⌘⇧/)**)
- **빠른 검색**: HUD가 열리면 검색창에 자동으로 포커스됩니다.
  - 메뉴 이름·하위 경로: 예) `새로운 탭`, `close window`, `텍스트 크기 확대`
  - 단축키 기호: 예) `⌘T`, `⌘+`
  - 영문 별칭: 예) `cmd w`, `shift cmd`, `opt s`, `ctrl cmd f`
- **닫기**: `Esc`, `⌘⇧/`, 또는 HUD 바깥 영역 클릭
- **종료**: 상단 메뉴바 아이콘 → **종료**

> 메뉴바에 등록되지 않고 앱 내부 키맵으로만 동작하는 단축키(예: 일부 웹 앱·에디터 전용 단축키)는 수집 대상에 포함되지 않습니다.

## 개발 및 테스트

```bash
swift build
swift test
```

## 라이선스

[MIT License](LICENSE)
