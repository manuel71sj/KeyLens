#!/usr/bin/env bash
# 이전 v*.*.* 태그부터 지정 태그까지의 커밋 제목을 기능·수정·기타로 분류해 마크다운 릴리즈 노트를 출력한다.
#   scripts/release-notes.sh v0.1.0
set -euo pipefail

tag="$1"
previous=$(git describe --tags --abbrev=0 --match 'v*.*.*' "$tag^" 2>/dev/null || true)
subjects=$(git log --no-merges --format='%s' "${previous:+$previous..}$tag")

section() {
  local lines
  lines=$(grep "$2" "$3" <<<"$subjects" || true)
  if [ -n "$lines" ]; then
    printf '## %s\n\n%s\n\n' "$1" "$(sed 's/^/- /' <<<"$lines")"
  fi
}

section "기능" -E '^feat'
section "수정" -E '^fix'
section "기타" -vE '^(feat|fix)'
