#!/usr/bin/python3
"""Work out how to resume an agent whose pane has no Program Resume record.

archive.lua calls this when Rex holds no trusted OSC 7577 record for a pane, as
for a codex started without the codex() shell function (the harness delegate
skill starts it directly). Prints {"command": [...], "cwd": "..."} as JSON, or
exits 1 when the conversation can't be identified with confidence.

  resume-fallback.py --agent codex --pid 1234 --cwd /path --block block:<uuid>
"""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

UUID = r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
# A thread is created a moment after its process starts; allow for clock rounding.
START_SLACK = 5


def ps(pid: int, field: str) -> str:
    result = subprocess.run(
        ["ps", "-o", f"{field}=", "-p", str(pid)],
        capture_output=True, text=True, check=False,
    )
    return result.stdout.strip()


def started_at(pid: int) -> float | None:
    """The process's start time, from its elapsed time ([[dd-]hh:]mm:ss)."""
    match = re.fullmatch(r"(?:(?:(\d+)-)?(\d+):)?(\d+):(\d+)", ps(pid, "etime"))
    if not match:
        return None
    days, hours, minutes, seconds = (int(part or 0) for part in match.groups())
    return time.time() - (((days * 24 + hours) * 60 + minutes) * 60 + seconds)


def codex(pid: int, cwd: str) -> list[str] | None:
    # Started as `codex resume <id>`: the conversation is named outright.
    explicit = re.search(rf"\bresume\s+({UUID})\b", ps(pid, "command"))
    if explicit:
        return ["codex", "resume", explicit.group(1)]
    # Otherwise the first interactive thread this directory got after the
    # process started. A conversation switched to inside the TUI is missed.
    start = started_at(pid)
    databases = sorted((Path.home() / ".codex").glob("state_*.sqlite"))
    if start is None or not databases:
        return None
    try:
        conn = sqlite3.connect(f"file:{databases[-1]}?mode=ro", uri=True, timeout=1.0)
        try:
            row = conn.execute(
                "SELECT id FROM threads WHERE cwd = ? AND originator = 'codex-tui'"
                " AND attached_thread_parent_id IS NULL AND created_at >= ?"
                " ORDER BY created_at ASC LIMIT 1",
                (cwd, int(start) - START_SLACK),
            ).fetchone()
        finally:
            conn.close()
    except sqlite3.Error:
        return None
    return ["codex", "resume", row[0]] if row else None


def claude(cwd: str, block: str) -> list[str] | None:
    # The SessionStart hook's output, which names the pane, is in the transcript.
    project = Path.home() / ".claude" / "projects" / re.sub(r"[^A-Za-z0-9]", "-", cwd)
    if not block or not project.is_dir():
        return None
    needle = f"REX_BLOCK={block}".encode()
    matches = []
    for transcript in project.glob("*.jsonl"):
        try:
            if needle in transcript.read_bytes():
                matches.append(transcript)
        except OSError:
            continue
    if not matches:
        return None
    newest = max(matches, key=lambda path: path.stat().st_mtime)
    return ["claude", "--resume", newest.stem]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--agent", required=True)
    parser.add_argument("--pid", type=int, required=True)
    parser.add_argument("--cwd", required=True)
    parser.add_argument("--block", default="")
    args = parser.parse_args()

    if args.agent == "codex":
        command = codex(args.pid, args.cwd)
    elif args.agent == "claude":
        command = claude(args.cwd, args.block)
    else:
        command = None
    if not command:
        return 1
    json.dump({"command": command, "cwd": args.cwd}, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
