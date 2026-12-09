# Rex 설정과 확장

원본은 `~/dotfiles/.config/rex`이며 `~/.config/rex`로 링크한다. 기본 `rex` CLI 사용법은 `rex` skill과 `rex __internal skill`을 따르고, 이 문서는 직접 만든 확장과 Lua API 주의사항만 정리한다.

## 단축키와 확장 구조

| 단축키 | 동작 |
| --- | --- |
| `Option+j/k` | 일반 터미널은 한 줄 아래/위로 스크롤한다. 마우스 입력을 받는 전체 화면 TUI에는 화면 중앙에 휠 두 칸을 전달한다(이동량은 앱 설정을 따른다). 화살표 키는 보내지 않는다 |
| `Option+Shift+j/k` | 한 페이지 아래/위로 스크롤한다. 전체 화면 TUI에는 PageDown/PageUp을 전달한다 |
| `` ` p `` → `h/j/k/l` → `Esc` | pane 크기 조절 모드에서 왼쪽/아래/위/오른쪽으로 반복 조절하고 Esc로 나온다 |
| `` ` a `` | **Retire**: 탭의 Activity 표시를 지우고 `retired` 세션으로 이동 |
| `` ` s `` | **Snooze**: `20m`, `3h30m`, `30s`, `14:30`, `Next week` 등 입력. 탭 이름이 `~HH:MM 제목`으로 바뀌고 시각이 되면 원래 세션으로 복귀해 `done` 상태로 표시 |
| `Option+,` / `Option+.` | 방문 기록을 따라 이전 pane으로 돌아가거나 앞으로 이동한다. 탭과 세션을 넘는 이동도 포함한다 |
| `Option+n` / `` ` d `` | 이 단축키로 아직 확인하지 않은 완료 탭을 최신순으로 방문한다. 순회 중 새 완료는 다음 목록에 들어가고, 모두 봤으면 현재 탭에 머문다. 새 작업 후 다시 `done`이 되면 재등록된다. 설치 이후 발생한 완료부터 기록한다 |
| `` ` 1 `` | 현재 세션의 첫 번째 탭으로 이동한다. 다른 탭이 `done`을 보고해 맨 앞으로 이동한 직후에는 이 키로 그 탭을 연다 |
| `` ` u `` | `retired` 또는 `snoozed` 탭을 원래 세션으로 복귀 |
| (자동) | `retired`나 `snoozed` 탭에서 대화를 이어 가면(에이전트가 새로 작업하거나 승인을 기다리면) 데몬이 5초 안에 원래 세션으로 되돌리고 snooze 예약을 지운다. 작업 중에 retire한 탭은 그 작업이 끝나도 남고, 그 뒤의 새 작업부터 되돌린다 |
| (자동) | 다른 탭에서 프로그램이 `done`을 보고하면 그 탭을 같은 세션의 첫 번째 위치로 옮긴다. 활성 탭과 포커스는 유지한다 |
| (에이전트) | 하네스 `rex-tabs` 스킬이 `rex do retire\|retire_pane\|unretire -s <pane> -b <pane>`과 `rex do snooze ... at=2h`로 같은 동작을 부른다. `at`(`20m`, `3h30m`, `1d`, `14:30`, `evening`, `tomorrow`, `next_week`)을 주면 시각 선택 창 없이 미룬다. CLI 호출(origin `api`)에서는 세션 선택·접기 같은 앱 화면 동작을 건너뛴다 |
| (액션 `retire_pane`) | pane 하나를 자기 탭으로 떼어 retire. 하네스 `delegate` 스킬이 위임 pane을 끝낼 때 `rex do retire_pane -b <pane>`으로 부른다 |
| (액션 `move_pane_to_tab`) | 커맨드 팔레트 `Move Pane to Tab…`으로 현재 포커스된 pane을 같은 세션의 다른 탭(Best Fit 분할) 또는 새 탭으로 이동한다(`move-pane.lua`). CLI에서는 `rex do move_pane_to_tab target=<window_id\|new>`로 호출 가능 |
| `cmd+w` / `alt+cmd+w` | 에이전트 탭을 닫으려 하면 닫지 않고 pane째로 retire |
| `` ` q `` | **Agent usage**: 하네스 `agent-usage` 대시보드(토큰, API 환산 비용, 구독 한도)를 현재 창 위 플로팅 pane으로 열고, 다시 누르면 닫는다. `~/.local/bin/agent-usage float --block <pane>`을 부른다 |
| `` ` m `` | **System Monitor**는 현재 탭에 `macmon` 플로팅 pane을 열고, 다시 누르면 닫습니다. Apple Silicon Mac의 CPU 사용률, RAM, 스왑, 메모리 압력을 표시합니다. Homebrew `macmon`은 `dots`의 `macmon` 프로필에 있습니다. |
| `` ` n `` | **Notion**: 현재 pane 오른쪽에 `terminal-browser`로 Notion을 열고, 다시 누르면 닫는다(액션 `open_notion`, pane label `Notion`). 로그인은 terminal-browser의 쿠키 저장소에 남는다. 하네스 `rex-notion` 스킬이 `rex do open_notion -s <pane> -b <pane>`으로 같은 동작을 부른다 |
| `` ` g `` | **Gmail**: `` ` n ``과 같은 방식으로 Gmail을 여닫는다(액션 `open_gmail`, pane label `Gmail`). 하네스 `rex-gmail` 스킬이 `rex do open_gmail -s <pane> -b <pane>`으로 부른다 |

- 공통 이동 로직은 `park.lua`, 상태 기록은 `~/.local/state/rex/park.json`에 둔다. 상태 파일은 임시 파일에 쓴 뒤 이름을 바꿔 교체한다.
- `retired`·`snoozed` 세션은 이름이 아니라 `~/.local/state/rex/buckets.json`에 기록한 세션 ID로 찾는다. 정리된 탭의 에이전트가 세션 이름을 바꿔도 그 세션을 계속 bucket으로 다룬다.
- 데몬(`park-daemon.lua`, LaunchAgent `dev.rex.park-daemon`, 설치 `install-park-daemon.sh`)이 snooze 복귀, 세션 정렬(`snoozed`, `retired`를 맨 아래 유지), 바뀐 bucket 세션 이름 복원을 맡는다. 세션 이름 변경은 그 세션에 attach한 스크립트만 할 수 있어 데몬이 맡는다. 로그는 `~/Library/Logs/rex-park-daemon.log`다.
- `retire.lua`의 에이전트 판별 목록:
  - `AGENT_COMMANDS`: `claude`, `codex`, `agy`
  - `AGENT_APPS` (Program Status OSC 7501): `claude-code`, `codex`, `antigravity` (`agy`는 foreground `agy`, Program Status `app: "antigravity"` 보고를 실측 확인함)

## 앱 설정 동기화 (`preferences.json`, `shortcuts.json`)

- Appearance와 UI 설정(`com.superlogical.rex`의 `Workspace.*`·`rex.*` 중 머신 전용·런타임 키 제외)은 `preferences.json`, 앱 단축키는 `shortcuts.json`에 스냅샷으로 저장한다.
- LaunchAgent(`dev.rex.prefs-sync`, `install-prefs-sync.sh`)가 `com.superlogical.rex.plist`와 `shortcuts.json` 변경을 감시(5분 디바운스 + 5분 주기 보조 확인)해 `sync-preferences.py export --commit`을 실행한다. `master` 브랜치이고 진행 중인 git 작업이나 다른 staged 변경이 없을 때만 해당 스냅샷 파일만 로컬 커밋하며 push는 하지 않는다. 로그는 `~/Library/Logs/rex-prefs-sync.log`다.
- 수동 확인과 복원: `sync-preferences.py status`, `sync-preferences.py export`, `sync-preferences.py apply [--dry-run]` (적용 후 Rex 재시작 필요).

## Worktree 정리 (`worktree-gc.py`)

- `~/Works`·`~/Projects` 아래 git 저장소의 linked worktree와 병합된 로컬 브랜치를 2단계로 정리한다.
  - **Cold GC** (기본 3일 미사용, 비활성·unlocked): `.next`, `build`, `.dart_tool`, `storybook-static`, `.turbo`, `target` 등 `git check-ignore`로 확인된 재생 가능 캐시·빌드 산출물만 삭제한다.
  - **Safe Full GC**: `git worktree lock` 없음, `git status` clean, `.worktree-carry`의 `copy` 항목이 `main`과 동일, 활성 프로세스 cwd 미점유(`lsof`), 보호 브랜치(`main`·`master`·`stage`·`prod`·`develop`)가 아니며 병합(`merge-base`·`gh pr merged`) 또는 원격 `[gone]` 상태일 때만 worktree와 로컬 브랜치를 제거한다.
- LaunchAgent(`dev.rex.worktree-gc`, `install-worktree-gc.sh`)가 하루 1회 `worktree-gc.py gc --fetch`를 실행한다. 로그는 `~/Library/Logs/rex-worktree-gc.log`다.
- 수동 확인과 실행: `worktree-gc.py status`, `worktree-gc.py gc --dry-run`, 또는 Rex 명령 팔레트 `Worktree GC (Run Safe Cleanup)` (`worktree_gc`).

## 프로그램 자동 Resume (`report-resume.py`, OSC 7577)

- `init.lua`에 `resume.trust.agy`(규칙 + `detect = true`)와 `resume.trust.codex`의 `flags`·`detect = true`를 등록해 서버 재시작 뒤 `--dangerously-skip-permissions`·`--dangerously-bypass-approvals-and-sandbox` 등 실행 플래그를 유지하며 자동 복구한다.
- **`agy`**: `~/.gemini/config/hooks.json`의 `rex-resume`(`PreInvocation`·`Stop`)이 `report-resume.py --agent agy`를 호출해 `OSC7577_TOKEN` 서명 시퀀스를 `agy` TTY로 전송한다.
- **`codex`**: Codex 0.174의 `SessionStart` 훅은 공유 데몬(`app-server-daemon`)에서 실행되어 pane의 `OSC7577_TOKEN`을 받지 못하므로, `.zshrc`의 `codex()` 함수가 경량 백그라운드 감시자(`report-resume.py --agent codex --watch`)를 띄워 `~/.codex/state_*.sqlite`의 스레드 변경을 감지해 TTY로 `OSC 7577`을 전송한다.

## 파일·폴더 링크 오프너 (`rex-nvim/`)

- `rex-nvim/install-rex-nvim.sh`가 `~/Applications/RexNvim.app`(`dev.rex.nvim-opener`)을 빌드해 코드·설정·Markdown 파일(48개 콘텐츠 타입)의 macOS 기본 앱과 `yazi://` 커스텀 URL 스킴 핸들러로 등록한다(일반 `file://` 폴더는 Finder, `https`는 Chrome 유지).
- Rex에서 `file://` 파일 링크를 클릭하면 활성 Rex pane의 픽셀 크기를 조회해 긴 쪽(Best Fit: `right` 또는 `below`)으로 매번 새 `rex split`을 열어 `nvim [+<line>] <file>`을 실행한다. macOS가 `file://` URL의 `#L<line>` fragment를 제거하므로, 활성 pane의 VT 출력(`format: "vt"`)에서 해당 파일의 최근 OSC 8 하이퍼링크를 읽어 줄 번호를 복원한다.
- `yazi:///절대경로` 링크를 클릭하면 같은 Best Fit 새 `rex split`에 `yazi <경로>`를 연다. 오류 로그는 `~/Library/Logs/rex-nvim-opener.log`다.

## Rex Lua API 주의사항

- 다른 pane의 Program Status(OSC 7501)를 지우는 API가 없으므로 해당 pane의 tty에 OSC를 직접 쓴다.
- `rex.block.call`은 스크립트 자신의 세션에만 닿는다. 다른 세션의 block은 `rex.call("block.method", { session_id = ... })`를 쓴다.
- 다른 세션에 작용하는 호출(`session.move`, `block.method` 등)은 먼저 `rex.session.attach`를 호출해야 한다.
- `rex.bind`는 대문자 키를 소문자로 처리한다(`` `>S `` = `` `>s ``). `rex.action`의 `keywords`는 문자열이어야 한다.
- `init.lua`에서는 이벤트와 타이머를 쓸 수 없고 `rex do` 스크립트에서만 동작한다. 서버 이벤트를 받으려면 `--all`로 실행한다. `session_moved` 이벤트는 공식 문서에 없지만 실제로 발행된다.
- Rex는 마지막 탭이 빠진 세션을 자동으로 제거한다.
