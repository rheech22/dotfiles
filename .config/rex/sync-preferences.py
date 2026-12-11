#!/usr/bin/python3
"""Export, apply, and check Rex app preferences and shortcuts in dotfiles."""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import subprocess
import sys
import tempfile
from datetime import datetime
from pathlib import Path
from typing import Any

DOMAIN = "com.superlogical.rex"
INCLUDE_PREFIXES = ("Workspace.", "rex.")
EXCLUDE_KEYS = frozenset(
    {
        "Workspace.activityGroupingResetToPriority",
        "Workspace.lastFocusedSession",
        "Workspace.launchKeyboardLayoutID",
        "Workspace.programActivitySeen",
        "Workspace.sidebarCollapsed",
        "rex.client.label",
        "rex.local-server.cached-route.v1",
        "rex.server.tailnet-hostname",
        "rex.sync.hosts-migrated.v1",
    }
)
ALLOWED_BRANCH = "master"
COMMIT_MESSAGE = "chore(rex): 앱 설정 스냅샷을 갱신한다"

SCRIPT_DIR = Path(__file__).resolve().parent
PREFS_TARGET = SCRIPT_DIR / "preferences.json"
SHORTCUTS_TARGET = SCRIPT_DIR / "shortcuts.json"
SHORTCUTS_SOURCE = (
    Path.home()
    / "Library"
    / "Application Support"
    / "com.superlogical.rex"
    / "Shortcuts"
    / "shortcuts.json"
)

GIT_IN_PROGRESS_MARKERS = (
    "MERGE_HEAD",
    "REBASE_HEAD",
    "CHERRY_PICK_HEAD",
    "BISECT_LOG",
    "rebase-merge",
    "rebase-apply",
    "index.lock",
)


def is_exportable_value(value: Any) -> bool:
    if isinstance(value, (bool, int, float, str)):
        return True
    if isinstance(value, list):
        return all(isinstance(item, (bool, int, float, str)) for item in value)
    return False


def read_live_preferences() -> dict[str, Any]:
    result = subprocess.run(
        ["/usr/bin/defaults", "export", DOMAIN, "-"],
        check=True,
        capture_output=True,
    )
    raw = plistlib.loads(result.stdout)
    filtered: dict[str, Any] = {}
    for key in sorted(raw.keys()):
        if not key.startswith(INCLUDE_PREFIXES):
            continue
        if key in EXCLUDE_KEYS:
            continue
        value = raw[key]
        if not is_exportable_value(value):
            continue
        filtered[key] = value
    return filtered


def format_json(data: Any) -> str:
    return json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def atomic_write_if_changed(path: Path, content: str) -> bool:
    if path.exists():
        try:
            if path.read_text(encoding="utf-8") == content:
                return False
        except OSError:
            pass
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise
    return True


def export_snapshots() -> list[Path]:
    changed: list[Path] = []
    prefs = read_live_preferences()
    if atomic_write_if_changed(PREFS_TARGET, format_json(prefs)):
        changed.append(PREFS_TARGET)

    if SHORTCUTS_SOURCE.is_file():
        shortcuts_data = json.loads(SHORTCUTS_SOURCE.read_text(encoding="utf-8"))
        if atomic_write_if_changed(SHORTCUTS_TARGET, format_json(shortcuts_data)):
            changed.append(SHORTCUTS_TARGET)

    return changed


def find_git() -> str:
    for candidate in ("/opt/homebrew/bin/git", "/usr/bin/git"):
        if os.access(candidate, os.X_OK):
            return candidate
    return "git"


def run_git(
    repo: Path, args: list[str], *, check: bool = True
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [find_git(), "-C", str(repo), *args],
        check=check,
        text=True,
        capture_output=True,
    )


def commit_snapshots(repo: Path, target_paths: list[Path]) -> str:
    rel_paths = [
        str(path.resolve().relative_to(repo.resolve()))
        for path in target_paths
        if path.exists()
    ]
    if not rel_paths:
        return "skip: no snapshot files present"

    status = run_git(repo, ["status", "--porcelain", "--", *rel_paths]).stdout.strip()
    if not status:
        return "noop: snapshots already clean in git"

    branch_res = run_git(repo, ["symbolic-ref", "--short", "-q", "HEAD"], check=False)
    branch = branch_res.stdout.strip()
    if branch_res.returncode != 0 or branch != ALLOWED_BRANCH:
        return f"skip: current branch is {branch or 'detached'} (expected {ALLOWED_BRANCH})"

    git_dir_str = run_git(repo, ["rev-parse", "--git-dir"]).stdout.strip()
    git_dir = (repo / git_dir_str).resolve()
    for marker in GIT_IN_PROGRESS_MARKERS:
        if (git_dir / marker).exists():
            return f"skip: git state marker present ({marker})"

    staged = run_git(repo, ["diff", "--cached", "--quiet"], check=False)
    if staged.returncode != 0:
        return "skip: staged changes exist in index"

    run_git(repo, ["add", "--", *rel_paths])
    run_git(repo, ["commit", "--only", "-m", COMMIT_MESSAGE, "--", *rel_paths])
    return f"committed: {', '.join(rel_paths)}"


def build_defaults_write_args(key: str, value: Any) -> list[str]:
    base = ["/usr/bin/defaults", "write", DOMAIN, key]
    if isinstance(value, bool):
        return [*base, "-bool", "true" if value else "false"]
    if isinstance(value, int):
        return [*base, "-int", str(value)]
    if isinstance(value, float):
        return [*base, "-float", repr(value)]
    if isinstance(value, str):
        return [*base, "-string", value]
    if isinstance(value, list):
        plist_xml = plistlib.dumps(value, fmt=plistlib.FMT_XML).decode("utf-8")
        return [*base, plist_xml]
    raise TypeError(f"Unsupported preference value type for {key}: {type(value).__name__}")


def values_equal(live: Any, saved: Any) -> bool:
    if type(live) is bool or type(saved) is bool:
        return type(live) is type(saved) and live == saved
    if isinstance(live, (int, float)) and isinstance(saved, (int, float)):
        return live == saved
    return live == saved


def diff_live_vs_saved() -> tuple[list[tuple[str, Any, Any]], bool]:
    live_prefs = read_live_preferences()
    saved_prefs: dict[str, Any] = (
        json.loads(PREFS_TARGET.read_text(encoding="utf-8"))
        if PREFS_TARGET.is_file()
        else {}
    )

    diffs: list[tuple[str, Any, Any]] = []
    for key in sorted(set(live_prefs) | set(saved_prefs)):
        live_val = live_prefs.get(key, "<unset>")
        saved_val = saved_prefs.get(key, "<unset>")
        if not values_equal(live_val, saved_val):
            diffs.append((key, live_val, saved_val))

    shortcuts_diff = False
    if SHORTCUTS_SOURCE.is_file() and SHORTCUTS_TARGET.is_file():
        live_sc = format_json(json.loads(SHORTCUTS_SOURCE.read_text(encoding="utf-8")))
        saved_sc = format_json(json.loads(SHORTCUTS_TARGET.read_text(encoding="utf-8")))
        shortcuts_diff = live_sc != saved_sc
    elif SHORTCUTS_SOURCE.is_file() != SHORTCUTS_TARGET.is_file():
        shortcuts_diff = True

    return diffs, shortcuts_diff


def log(message: str, *, err: bool = False) -> None:
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    stream = sys.stderr if err else sys.stdout
    print(f"[{stamp}] {message}", file=stream)


def cmd_export(args: argparse.Namespace) -> int:
    changed = export_snapshots()
    if changed:
        names = ", ".join(path.name for path in changed)
        log(f"updated: {names}")

    if args.commit:
        repo_res = run_git(SCRIPT_DIR, ["rev-parse", "--show-toplevel"], check=False)
        if repo_res.returncode != 0:
            log("skip: not inside a git repository", err=True)
            return 0
        repo = Path(repo_res.stdout.strip())
        try:
            outcome = commit_snapshots(repo, [PREFS_TARGET, SHORTCUTS_TARGET])
        except subprocess.CalledProcessError as exc:
            detail = (exc.stderr or exc.stdout or str(exc)).strip()
            log(f"commit failed: {detail}", err=True)
            return 1
        if outcome != "noop: snapshots already clean in git":
            log(outcome)
    return 0


def cmd_apply(args: argparse.Namespace) -> int:
    if not PREFS_TARGET.is_file():
        print(f"missing {PREFS_TARGET}", file=sys.stderr)
        return 1

    saved_prefs: dict[str, Any] = json.loads(PREFS_TARGET.read_text(encoding="utf-8"))
    live_prefs = read_live_preferences()

    to_write: list[tuple[str, Any]] = []
    for key, value in saved_prefs.items():
        if key not in live_prefs or not values_equal(live_prefs[key], value):
            to_write.append((key, value))

    shortcuts_changed = False
    shortcuts_content = ""
    if SHORTCUTS_TARGET.is_file():
        shortcuts_data = json.loads(SHORTCUTS_TARGET.read_text(encoding="utf-8"))
        shortcuts_content = format_json(shortcuts_data)
        if SHORTCUTS_SOURCE.is_file():
            live_sc = format_json(
                json.loads(SHORTCUTS_SOURCE.read_text(encoding="utf-8"))
            )
            shortcuts_changed = live_sc != shortcuts_content
        else:
            shortcuts_changed = True

    if not to_write and not shortcuts_changed:
        print("already up to date")
        return 0

    for key, value in to_write:
        if args.dry_run:
            print(f"[dry-run] {key}: {live_prefs.get(key, '<unset>')!r} -> {value!r}")
        else:
            subprocess.run(build_defaults_write_args(key, value), check=True)
            print(f"applied: {key} = {value!r}")

    if shortcuts_changed:
        if args.dry_run:
            print(f"[dry-run] copy {SHORTCUTS_TARGET.name} -> {SHORTCUTS_SOURCE}")
        else:
            atomic_write_if_changed(SHORTCUTS_SOURCE, shortcuts_content)
            print(f"applied: {SHORTCUTS_SOURCE}")

    if not args.dry_run:
        running = subprocess.run(
            ["/usr/bin/pgrep", "-x", "Rex"], capture_output=True
        ).returncode == 0
        if running:
            print("note: restart Rex.app to pick up updated preferences")
    return 0


def cmd_status(_args: argparse.Namespace) -> int:
    diffs, shortcuts_diff = diff_live_vs_saved()
    if not diffs and not shortcuts_diff:
        print("in sync")
        return 0
    for key, live_val, saved_val in diffs:
        print(f"pref diff: {key}: live={live_val!r} saved={saved_val!r}")
    if shortcuts_diff:
        print("shortcuts diff: live differs from saved shortcuts.json")
    return 1


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sync Rex app preferences and shortcuts with dotfiles."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_export = sub.add_parser("export", help="Export live Rex settings to dotfiles")
    p_export.add_argument(
        "--commit",
        action="store_true",
        help="Commit only the snapshot files when git guards pass",
    )
    p_export.set_defaults(func=cmd_export)

    p_apply = sub.add_parser("apply", help="Apply saved Rex settings to this Mac")
    p_apply.add_argument(
        "--dry-run", action="store_true", help="Show changes without applying"
    )
    p_apply.set_defaults(func=cmd_apply)

    p_status = sub.add_parser("status", help="Compare live settings against dotfiles")
    p_status.set_defaults(func=cmd_status)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
