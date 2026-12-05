#!/usr/bin/python3
"""Emit a signed OSC 7577 Program Resume sequence to the owning Rex pane TTY.

Intended to be invoked from agent CLI hooks (agy, codex) so Rex can auto-resume
the conversation after a server restart using the matching init.lua trust rule.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)

AGENT_SPECS: dict[str, dict[str, Any]] = {
    "agy": {
        "process_names": frozenset({"agy"}),
        "payload_keys": ("conversationId", "conversation_id", "session_id", "sessionId"),
        "env_keys": ("ANTIGRAVITY_CONVERSATION_ID",),
        "argv": lambda uid: ["agy", "--resume", uid],
    },
    "codex": {
        "process_names": frozenset({"codex"}),
        "payload_keys": ("session_id", "sessionId", "thread_id", "threadId"),
        "env_keys": ("CODEX_SESSION_ID", "CODEX_THREAD_ID"),
        "argv": lambda uid: ["codex", "resume", uid],
    },
}


def b64(text: str) -> str:
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def read_stdin_json() -> dict[str, Any]:
    if sys.stdin is None or sys.stdin.isatty():
        return {}
    try:
        raw = sys.stdin.read().strip()
    except OSError:
        return {}
    if not raw:
        return {}
    try:
        parsed = json.loads(raw)
        return parsed if isinstance(parsed, dict) else {}
    except json.JSONDecodeError:
        return {}


def extract_uuid(agent: str, payload: dict[str, Any]) -> str | None:
    spec = AGENT_SPECS[agent]
    for key in spec["payload_keys"]:
        val = payload.get(key)
        if isinstance(val, str) and UUID_RE.match(val.strip()):
            return val.strip()
    for env_key in spec["env_keys"]:
        val = os.environ.get(env_key, "").strip()
        if UUID_RE.match(val):
            return val
    return None


def ps_info(pid: int) -> tuple[int, str, str] | None:
    try:
        res = subprocess.run(
            ["/bin/ps", "-o", "ppid=,tty=,comm=", "-p", str(pid)],
            text=True,
            capture_output=True,
            timeout=2,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if res.returncode != 0:
        return None
    line = res.stdout.strip()
    if not line:
        return None
    parts = line.split(None, 2)
    if len(parts) < 3:
        return None
    try:
        ppid = int(parts[0])
    except ValueError:
        return None
    return ppid, parts[1].strip(), parts[2].strip()


def pid_cwd(pid: int) -> str | None:
    lsof = "/usr/sbin/lsof" if os.access("/usr/sbin/lsof", os.X_OK) else shutil.which("lsof")
    if not lsof:
        return None
    try:
        res = subprocess.run(
            [lsof, "-a", "-d", "cwd", "-p", str(pid), "-Fn"],
            text=True,
            capture_output=True,
            timeout=2,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    for line in res.stdout.splitlines():
        if line.startswith("n") and len(line) > 1:
            return line[1:]
    return None


def find_owner_via_ppid(process_names: frozenset[str]) -> tuple[int, str] | None:
    pid = os.getppid()
    for _ in range(16):
        if pid <= 1:
            break
        info = ps_info(pid)
        if not info:
            break
        ppid, tty, comm = info
        name = Path(comm).name
        if name in process_names and tty and tty != "??":
            return pid, f"/dev/{tty}"
        if ppid == pid:
            break
        pid = ppid
    return None


def find_rex_bin() -> str | None:
    rex_dir = os.environ.get("REX_BIN_DIR")
    if rex_dir:
        candidate = Path(rex_dir) / "rex"
        if os.access(candidate, os.X_OK):
            return str(candidate)
    return shutil.which("rex")


def find_owner_via_rex(process_names: frozenset[str]) -> tuple[int, str, str | None] | None:
    if not os.environ.get("REX_BLOCK"):
        return None
    rex_bin = find_rex_bin()
    if not rex_bin:
        return None
    try:
        res = subprocess.run(
            [rex_bin, "block", "call", "process"],
            text=True,
            capture_output=True,
            timeout=2,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if res.returncode != 0:
        return None
    try:
        data = json.loads(res.stdout)
    except json.JSONDecodeError:
        return None
    fg = data.get("foreground") if isinstance(data, dict) else None
    if not isinstance(fg, dict):
        return None
    pid = fg.get("pid")
    name = fg.get("name") or (Path(fg["path"]).name if fg.get("path") else "")
    if not isinstance(pid, int) or name not in process_names:
        return None
    info = ps_info(pid)
    if not info:
        return None
    _ppid, tty, _comm = info
    if not tty or tty == "??":
        return None
    return pid, f"/dev/{tty}", fg.get("cwd")


def emit_osc7577(
    tty_path: str, pid: int, argv: list[str], cwd: str | None, token: str
) -> bool:
    parts = [
        f"pid={pid}",
        f"time={int(time.time())}",
        f"argv={','.join(b64(arg) for arg in argv)}",
    ]
    if cwd:
        parts.append(f"cwd={b64(cwd)}")
    body = ":".join(parts)
    mac = hashlib.sha256(f"{body}:{token}".encode("utf-8")).hexdigest()
    seq = f"\x1b]7577;{body}:mac={mac}\x1b\\"
    try:
        with open(tty_path, "wb") as handle:
            handle.write(seq.encode("ascii"))
            handle.flush()
        return True
    except OSError:
        return False


def debug_log(message: str) -> None:
    path = os.environ.get("REX_RESUME_DEBUG", "").strip()
    if not path:
        return
    try:
        with open(path, "a", encoding="utf-8") as handle:
            handle.write(f"[{int(time.time())}] {message}\n")
    except OSError:
        pass


CODEX_NON_INTERACTIVE = frozenset(
    {
        "exec",
        "e",
        "review",
        "login",
        "logout",
        "mcp",
        "plugin",
        "app-server",
        "remote-control",
        "app",
        "completion",
        "update",
        "doctor",
        "sandbox",
        "debug",
        "apply",
        "a",
        "archive",
        "delete",
        "unarchive",
        "cloud",
        "exec-server",
        "features",
        "help",
        "-h",
        "--help",
        "-V",
        "--version",
    }
)


def find_child_agent(parent_pid: int, process_names: frozenset[str]) -> tuple[int, str] | None:
    try:
        res = subprocess.run(
            ["/bin/ps", "-axo", "pid=,ppid=,tty=,comm="],
            text=True,
            capture_output=True,
            timeout=2,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if res.returncode != 0:
        return None
    for line in res.stdout.splitlines():
        parts = line.split(None, 3)
        if len(parts) < 4:
            continue
        try:
            pid = int(parts[0])
            ppid = int(parts[1])
        except ValueError:
            continue
        tty = parts[2].strip()
        name = Path(parts[3].strip()).name
        if ppid == parent_pid and name in process_names and tty and tty != "??":
            return pid, f"/dev/{tty}"
    return None


def pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def codex_state_db_path() -> Path | None:
    codex_home = Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex")))
    candidates = sorted(codex_home.glob("state_*.sqlite"))
    return candidates[-1] if candidates else None


def read_codex_threads_for_cwd(db_path: Path, cwd: str) -> dict[str, int]:
    if not db_path.is_file():
        return {}
    targets = {cwd}
    try:
        targets.add(str(Path(cwd).resolve()))
    except OSError:
        pass
    placeholders = ",".join("?" for _ in targets)
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=1.0)
        try:
            rows = conn.execute(
                f"SELECT id, updated_at FROM threads WHERE cwd IN ({placeholders})",
                tuple(targets),
            ).fetchall()
        finally:
            conn.close()
    except sqlite3.Error:
        return {}
    result: dict[str, int] = {}
    for tid, updated in rows:
        if isinstance(tid, str) and UUID_RE.match(tid) and isinstance(updated, int):
            result[tid] = updated
    return result


def extract_cli_resume_uuid(agent: str, cli_args: list[str]) -> str | None:
    if agent == "codex":
        for i, arg in enumerate(cli_args):
            if arg == "resume" and i + 1 < len(cli_args):
                cand = cli_args[i + 1]
                if UUID_RE.match(cand):
                    return cand
    elif agent == "agy":
        for i, arg in enumerate(cli_args):
            if arg in ("--resume", "-r", "--conversation") and i + 1 < len(cli_args):
                cand = cli_args[i + 1]
                if UUID_RE.match(cand):
                    return cand
    return None


def watch_codex(parent_pid: int, cwd: str, cli_args: list[str], token: str) -> int:
    for arg in cli_args:
        if arg in CODEX_NON_INTERACTIVE:
            return 0
        if not arg.startswith("-"):
            break

    spec = AGENT_SPECS["codex"]
    db_path = codex_state_db_path()
    baseline = read_codex_threads_for_cwd(db_path, cwd) if db_path else {}

    owner_pid: int | None = None
    tty_path: str | None = None
    deadline = time.time() + 10.0
    while time.time() < deadline:
        found = find_child_agent(parent_pid, spec["process_names"])
        if found:
            owner_pid, tty_path = found
            break
        time.sleep(0.2)

    if not owner_pid or not tty_path:
        debug_log(f"watch abort: codex child not found under ppid={parent_pid}")
        return 0

    last_reported: str | None = None
    explicit_uid = extract_cli_resume_uuid("codex", cli_args)
    if explicit_uid:
        ok = emit_osc7577(tty_path, owner_pid, spec["argv"](explicit_uid), cwd, token)
        debug_log(f"watch emit explicit ok={ok} pid={owner_pid} uid={explicit_uid}")
        if ok:
            last_reported = explicit_uid

    while pid_alive(owner_pid):
        if db_path is None:
            db_path = codex_state_db_path()
        if db_path is not None:
            current = read_codex_threads_for_cwd(db_path, cwd)
            changed = [
                (updated, tid)
                for tid, updated in current.items()
                if updated > baseline.get(tid, -1)
            ]
            if changed:
                changed.sort(reverse=True)
                newest_updated, newest_tid = changed[0]
                baseline[newest_tid] = newest_updated
                if newest_tid != last_reported:
                    ok = emit_osc7577(
                        tty_path, owner_pid, spec["argv"](newest_tid), cwd, token
                    )
                    debug_log(
                        f"watch emit db ok={ok} pid={owner_pid} uid={newest_tid}"
                    )
                    if ok:
                        last_reported = newest_tid
        time.sleep(2.0)

    return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Emit an OSC 7577 resume record for agy or codex."
    )
    parser.add_argument("--agent", choices=sorted(AGENT_SPECS), required=True)
    parser.add_argument(
        "--json-stdout",
        default="",
        help="Optional JSON string to print to stdout (for hook protocols that expect JSON)",
    )
    parser.add_argument(
        "--watch",
        action="store_true",
        help="Sidecar watch mode for codex launched from shell",
    )
    parser.add_argument("--parent-pid", type=int, default=0)
    parser.add_argument("--cwd", default="")
    parser.add_argument("cli_args", nargs="*")
    args = parser.parse_args()

    if args.watch:
        token = os.environ.get("OSC7577_TOKEN", "").strip()
        if not token or args.agent != "codex" or args.parent_pid <= 1:
            return 0
        return watch_codex(
            args.parent_pid, args.cwd or os.getcwd(), args.cli_args, token
        )

    payload = read_stdin_json()

    if args.json_stdout:
        print(args.json_stdout)

    token = os.environ.get("OSC7577_TOKEN", "").strip()
    debug_log(
        f"agent={args.agent} has_token={bool(token)} rex_block={os.environ.get('REX_BLOCK','')} "
        f"payload_keys={sorted(payload.keys())} ppid={os.getppid()}"
    )
    if not token:
        debug_log("abort: missing OSC7577_TOKEN")
        return 0

    uid = extract_uuid(args.agent, payload)
    if not uid:
        debug_log(f"abort: no uuid in payload={payload!r}")
        return 0

    spec = AGENT_SPECS[args.agent]
    owner_pid: int | None = None
    tty_path: str | None = None
    cwd: str | None = None

    found = find_owner_via_ppid(spec["process_names"])
    if found:
        owner_pid, tty_path = found
    else:
        rex_found = find_owner_via_rex(spec["process_names"])
        if rex_found:
            owner_pid, tty_path, cwd = rex_found

    if not owner_pid or not tty_path:
        debug_log(f"abort: no owner/tty found (ppid={os.getppid()})")
        return 0

    if not cwd:
        for key in ("cwd", "workspaceRoot", "workingDirectory"):
            val = payload.get(key)
            if isinstance(val, str) and val.startswith("/"):
                cwd = val
                break
    if not cwd:
        cwd = pid_cwd(owner_pid) or os.getcwd()

    argv = spec["argv"](uid)
    ok = emit_osc7577(tty_path, owner_pid, argv, cwd, token)
    debug_log(f"emit ok={ok} pid={owner_pid} tty={tty_path} cwd={cwd} argv={argv}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
