# AGENTS.md

이 저장소(`~/dotfiles`)에서 작업할 때 따르는 프로젝트 규칙이다.

## 소유 경계

- `~/dotfiles`는 앱 설정, 개인 스크립트, Homebrew 패키지 프로필을 소유한다.
- 에이전트 전역 지침, 스킬, 훅, 런타임 설정(`~/.claude`, `~/.codex`, `~/.agents`, `~/.gemini`)은 별도 저장소 `~/Projects/harness`가 소유한다. 두 저장소는 같은 경로를 점유하지 않으며, 경계는 `tools/dots/test/agent-ownership.test.ts`로 검증한다.
- 머신 전용 파일(`~/.config/zsh/.*.local`, `~/.gitconfig.local`, `~/.config/dotfiles/machine.env`, Collie `.env`)은 저장소에서 생성·링크·수정하지 않는다.

## 변경과 적용

- 링크 추가·변경은 `tools/dots/src/manifest.ts`에 선언하고 `dots links plan <id>` 확인 뒤 `dots links apply <id>`로 적용한다.
- Homebrew 의존성은 `tools/dots/src/deps-manifest.ts`의 프로필에 선언한다.
- `tools/dots/` 코드를 바꿨으면 빌드(`pnpm build`)와 테스트(`pnpm test`)로 검증한다.

## 하위 구성 문서

- Rex 터미널 확장(`park`, `retire`, `snooze`, 데몬)과 Rex Lua API 주의사항은 `.config/rex/README.md`가 소유한다.
