#!/usr/bin/python3
"""Inspect and safely garbage-collect git worktrees, caches, and merged branches."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any

DEFAULT_ROOTS = (Path.home() / "Works", Path.home() / "Projects")
PROTECTED_BRANCHES = frozenset(
    {"main", "master", "stage", "staging", "stg", "prod", "production", "develop", "dev"}
)
COLD_ARTIFACT_NAMES = frozenset(
    {
        ".next",
        ".nuxt",
        ".svelte-kit",
        ".turbo",
        ".parcel-cache",
        ".vite",
        ".dart_tool",
        "storybook-static",
        "build",
        "dist",
        "target",
        ".venv",
        "DerivedData",
    }
)
GIT_TIMEOUT_EXIT = 124
# Removing a multi-GB worktree takes far longer than a query; killing git
# mid-removal leaves the worktree half deleted.
WORKTREE_REMOVE_TIMEOUT = 1800
SKIP_WALK_NAMES =frozenset({".git", "node_modules", "_worktrees"})


@dataclass
class WorktreeInfo:
    path: Path
    head: str = ""
    branch: str = ""
    detached: bool = False
    bare: bool = False
    locked: bool = False
    lock_reason: str = ""
    prunable: bool = False
    is_main: bool = False


@dataclass
class RepoInfo:
    main_path: Path
    common_dir: Path
    worktrees: list[WorktreeInfo] = field(default_factory=list)


def log(message: str, *, err: bool = False) -> None:
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    stream = sys.stderr if err else sys.stdout
    print(f"[{stamp}] {message}", file=stream)


def find_bin(name: str, candidates: tuple[str, ...]) -> str | None:
    for path in candidates:
        if os.access(path, os.X_OK):
            return path
    return shutil.which(name)


GIT_BIN = find_bin("git", ("/opt/homebrew/bin/git", "/usr/bin/git")) or "git"
GH_BIN = find_bin("gh", ("/opt/homebrew/bin/gh", "/usr/local/bin/gh"))
LSOF_BIN = find_bin("lsof", ("/usr/sbin/lsof", "/usr/bin/lsof")) or "lsof"


def run_git(
    repo: Path,
    args: list[str],
    *,
    check: bool = True,
    timeout: int = 15,
) -> subprocess.CompletedProcess[str]:
    command = [GIT_BIN, "-C", str(repo), *args]
    try:
        return subprocess.run(
            command,
            check=check,
            text=True,
            capture_output=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        # A timeout must not abort the whole run; callers treat non-zero as "skip".
        if check:
            raise
        return subprocess.CompletedProcess(
            command, GIT_TIMEOUT_EXIT, "", f"timed out after {timeout}s"
        )


def discover_repos(roots: list[Path]) -> list[RepoInfo]:
    seen_common: set[Path] = set()
    repos: list[RepoInfo] = []

    candidates: list[Path] = []
    for root in roots:
        if not root.is_dir():
            continue
        try:
            entries = sorted(root.iterdir())
        except OSError:
            continue
        for entry in entries:
            if entry.name.startswith(".") or entry.name == "_worktrees":
                continue
            if not entry.is_dir() or entry.is_symlink():
                continue
            if (entry / ".git").exists():
                candidates.append(entry)
                continue
            # Container layout (e.g. ~/Works/socra-ai-web/main)
            try:
                sub_entries = sorted(entry.iterdir())
            except OSError:
                continue
            for sub in sub_entries:
                if sub.name.startswith(".") or sub.is_symlink() or not sub.is_dir():
                    continue
                if (sub / ".git").exists():
                    candidates.append(sub)

    for candidate in candidates:
        res = run_git(candidate, ["rev-parse", "--git-common-dir"], check=False)
        if res.returncode != 0:
            continue
        common_raw = Path(res.stdout.strip())
        common_dir = (
            common_raw if common_raw.is_absolute() else (candidate / common_raw)
        ).resolve()
        if common_dir in seen_common:
            continue
        seen_common.add(common_dir)

        worktrees = list_worktrees(candidate)
        if not worktrees:
            continue
        repos.append(
            RepoInfo(
                main_path=worktrees[0].path,
                common_dir=common_dir,
                worktrees=worktrees,
            )
        )

    return repos


def list_worktrees(repo: Path) -> list[WorktreeInfo]:
    res = run_git(repo, ["worktree", "list", "--porcelain"], check=False)
    if res.returncode != 0:
        return []

    worktrees: list[WorktreeInfo] = []
    current: WorktreeInfo | None = None
    for raw_line in res.stdout.splitlines():
        line = raw_line.strip()
        if not line:
            if current is not None:
                worktrees.append(current)
                current = None
            continue
        if line.startswith("worktree "):
            if current is not None:
                worktrees.append(current)
            path = Path(line[len("worktree ") :]).resolve()
            current = WorktreeInfo(path=path, is_main=(len(worktrees) == 0))
        elif current is None:
            continue
        elif line.startswith("HEAD "):
            current.head = line[len("HEAD ") :]
        elif line.startswith("branch "):
            ref = line[len("branch ") :]
            prefix = "refs/heads/"
            current.branch = ref[len(prefix) :] if ref.startswith(prefix) else ref
        elif line == "detached":
            current.detached = True
        elif line == "bare":
            current.bare = True
        elif line == "locked":
            current.locked = True
        elif line.startswith("locked "):
            current.locked = True
            current.lock_reason = line[len("locked ") :]
        elif line == "prunable" or line.startswith("prunable "):
            current.prunable = True

    if current is not None:
        worktrees.append(current)
    return worktrees


def get_active_cwds() -> set[Path] | None:
    try:
        res = subprocess.run(
            [LSOF_BIN, "-u", str(os.getuid()), "-a", "-d", "cwd", "-Fn"],
            text=True,
            capture_output=True,
            timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if res.returncode not in (0, 1):
        return None
    cwds: set[Path] = set()
    for line in res.stdout.splitlines():
        if line.startswith("n") and len(line) > 1:
            try:
                cwds.add(Path(line[1:]).resolve())
            except OSError:
                continue
    return cwds


def is_path_active(target: Path, active_cwds: set[Path] | None) -> bool:
    if active_cwds is None:
        return True  # fail-safe: treat as active when lsof cannot verify
    resolved = target.resolve()
    for cwd in active_cwds:
        if cwd == resolved or resolved in cwd.parents:
            return True
    return False


def parse_carry_copies(main_path: Path) -> list[str]:
    manifest = main_path / ".worktree-carry"
    if not manifest.is_file():
        return []
    copies: list[str] = []
    try:
        lines = manifest.read_text(encoding="utf-8").splitlines()
    except OSError:
        return []
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) == 2 and parts[1] == "copy":
            rel = parts[0].lstrip("/")
            if ".." not in Path(rel).parts:
                copies.append(rel)
    return copies


def hash_path(path: Path) -> str | None:
    if not path.exists() or path.is_symlink():
        return None
    digest = hashlib.sha256()
    if path.is_file():
        digest.update(b"F")
        digest.update(path.read_bytes())
        return digest.hexdigest()
    if path.is_dir():
        digest.update(b"D")
        for root, dirs, files in os.walk(path):
            dirs.sort()
            files.sort()
            rel_root = Path(root).relative_to(path).as_posix()
            for fname in files:
                fpath = Path(root) / fname
                digest.update(f"{rel_root}/{fname}\0".encode("utf-8"))
                if fpath.is_symlink():
                    digest.update(b"L" + os.readlink(fpath).encode("utf-8"))
                else:
                    digest.update(b"F" + fpath.read_bytes())
        return digest.hexdigest()
    return None


def find_modified_carry_copies(main_path: Path, wt_path: Path) -> list[str]:
    modified: list[str] = []
    for rel in parse_carry_copies(main_path):
        wt_item = wt_path / rel
        if not wt_item.exists() or wt_item.is_symlink():
            continue
        main_item = main_path / rel
        if not main_item.exists():
            modified.append(rel)
            continue
        if hash_path(wt_item) != hash_path(main_item):
            modified.append(rel)
    return modified


def worktree_age_seconds(wt_path: Path) -> float:
    now = time.time()
    latest = 0.0
    if not wt_path.exists():
        return 0.0

    def record(p: Path) -> None:
        nonlocal latest
        try:
            st = p.lstat()
            if st.st_mtime > latest:
                latest = st.st_mtime
        except OSError:
            pass

    record(wt_path)
    git_pointer = wt_path / ".git"
    record(git_pointer)
    if git_pointer.is_file():
        try:
            text = git_pointer.read_text(encoding="utf-8").strip()
            if text.startswith("gitdir:"):
                gd_raw = Path(text[len("gitdir:") :].strip())
                gd = gd_raw if gd_raw.is_absolute() else (wt_path / gd_raw)
                for name in ("HEAD", "index", "ORIG_HEAD", "COMMIT_EDITMSG"):
                    record(gd / name)
        except OSError:
            pass

    try:
        for entry in wt_path.iterdir():
            if entry.name in ("node_modules", ".git"):
                continue
            record(entry)
    except OSError:
        pass

    return max(0.0, now - latest) if latest > 0 else 0.0


def resolve_default_ref(main_path: Path) -> str | None:
    res = run_git(
        main_path, ["symbolic-ref", "-q", "refs/remotes/origin/HEAD"], check=False
    )
    if res.returncode == 0 and res.stdout.strip():
        return res.stdout.strip()
    for ref in (
        "refs/remotes/origin/main",
        "refs/remotes/origin/master",
        "refs/heads/main",
        "refs/heads/master",
    ):
        if run_git(main_path, ["show-ref", "--verify", "--quiet", ref], check=False).returncode == 0:
            return ref
    return None


def is_github_origin(main_path: Path) -> bool:
    res = run_git(main_path, ["remote", "get-url", "origin"], check=False)
    return res.returncode == 0 and "github.com" in res.stdout.lower()


def check_gh_pr_merged(main_path: Path, branch: str) -> bool:
    if not GH_BIN or not is_github_origin(main_path):
        return False
    try:
        res = subprocess.run(
            [
                GH_BIN,
                "pr",
                "list",
                "--head",
                branch,
                "--state",
                "merged",
                "--json",
                "number",
                "--limit",
                "1",
            ],
            cwd=str(main_path),
            text=True,
            capture_output=True,
            timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    if res.returncode != 0:
        return False
    try:
        data = json.loads(res.stdout)
        return isinstance(data, list) and len(data) > 0
    except json.JSONDecodeError:
        return False


def get_branch_merge_status(
    main_path: Path,
    branch: str,
    default_ref: str | None,
    *,
    use_gh: bool,
) -> str:
    if not branch:
        return "detached"
    if branch in PROTECTED_BRANCHES:
        return "protected"

    if default_ref:
        anc = run_git(
            main_path,
            ["merge-base", "--is-ancestor", f"refs/heads/{branch}", default_ref],
            check=False,
        )
        if anc.returncode == 0:
            return "merged"

    track = run_git(
        main_path,
        ["for-each-ref", "--format=%(upstream:track)", f"refs/heads/{branch}"],
        check=False,
    )
    if track.returncode == 0 and track.stdout.strip() == "[gone]":
        return "gone"

    if use_gh and check_gh_pr_merged(main_path, branch):
        return "pr-merged"

    return "unmerged"


def is_worktree_clean(wt_path: Path) -> bool:
    res = run_git(
        wt_path, ["--no-optional-locks", "status", "--porcelain"], check=False
    )
    return res.returncode == 0 and res.stdout.strip() == ""


def find_cold_artifacts(
    wt_path: Path, *, include_node_modules: bool = False, max_depth: int = 3
) -> list[Path]:
    targets = set(COLD_ARTIFACT_NAMES)
    if include_node_modules:
        targets.add("node_modules")

    found: list[Path] = []
    if not wt_path.is_dir():
        return found

    root_depth = len(wt_path.parts)
    for current_root, dirs, _files in os.walk(wt_path, topdown=True):
        cur = Path(current_root)
        depth = len(cur.parts) - root_depth
        if depth >= max_depth:
            dirs[:] = []
            continue

        kept: list[str] = []
        for dname in sorted(dirs):
            child = cur / dname
            if child.is_symlink():
                continue
            if dname in targets:
                rel = child.relative_to(wt_path).as_posix()
                ign = run_git(wt_path, ["check-ignore", "-q", "--", rel], check=False)
                if ign.returncode == 0:
                    found.append(child)
                    continue  # do not descend into matched artifact dir
            if dname in SKIP_WALK_NAMES or dname.startswith("."):
                continue
            kept.append(dname)
        dirs[:] = kept

    return found


def du_bytes(path: Path) -> int:
    if not path.exists():
        return 0
    try:
        res = subprocess.run(
            ["/usr/bin/du", "-sk", str(path)],
            text=True,
            capture_output=True,
            timeout=15,
        )
        if res.returncode == 0:
            kb = int(res.stdout.split()[0])
            return kb * 1024
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return 0


def human_bytes(size: int) -> str:
    value = float(size)
    for unit in ("B", "K", "M", "G", "T"):
        if value < 1024.0 or unit == "T":
            return f"{value:.1f}{unit}" if unit != "B" else f"{int(value)}B"
        value /= 1024.0
    return f"{size}B"


def format_age(seconds: float) -> str:
    if seconds < 3600:
        return f"{int(seconds // 60)}m"
    if seconds < 86400:
        return f"{seconds / 3600:.1f}h"
    return f"{seconds / 86400:.1f}d"


def find_orphan_merged_branches(
    repo: RepoInfo, default_ref: str | None
) -> list[tuple[str, str]]:
    checked_out = {wt.branch for wt in repo.worktrees if wt.branch}
    res = run_git(
        repo.main_path,
        ["for-each-ref", "--format=%(refname:short)\t%(upstream:track)", "refs/heads"],
        check=False,
    )
    if res.returncode != 0:
        return []

    orphans: list[tuple[str, str]] = []
    for line in res.stdout.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t", 1)
        branch = parts[0].strip()
        track = parts[1].strip() if len(parts) > 1 else ""
        if branch in checked_out or branch in PROTECTED_BRANCHES:
            continue
        if track == "[gone]":
            orphans.append((branch, "gone"))
            continue
        if default_ref:
            anc = run_git(
                repo.main_path,
                ["merge-base", "--is-ancestor", f"refs/heads/{branch}", default_ref],
                check=False,
            )
            if anc.returncode == 0:
                orphans.append((branch, "merged"))
    return orphans


def evaluate_worktree(
    repo: RepoInfo,
    wt: WorktreeInfo,
    *,
    default_ref: str | None,
    active_cwds: set[Path] | None,
    cold_days: float,
    warn_days: float,
    min_age_minutes: float,
    include_node_modules: bool,
    use_gh: bool,
) -> dict[str, Any]:
    info: dict[str, Any] = {
        "repo": str(repo.main_path),
        "path": str(wt.path),
        "branch": wt.branch or "(detached)",
        "locked": wt.locked,
        "prunable": wt.prunable,
        "exists": wt.path.exists(),
        "action": "keep",
        "reasons": [],
        "cold_artifacts": [],
        "reclaimable_bytes": 0,
    }

    if wt.prunable and not wt.path.exists():
        if wt.locked:
            info["action"] = "keep"
            info["reasons"].append("locked")
        else:
            info["action"] = "prune"
            info["reasons"].append("missing-dir")
        return info

    # Guard against stale worktree pointers from copied .git directories
    wt_common_res = run_git(wt.path, ["rev-parse", "--git-common-dir"], check=False)
    if wt_common_res.returncode == 0:
        wt_common_raw = Path(wt_common_res.stdout.strip())
        wt_common = (
            wt_common_raw
            if wt_common_raw.is_absolute()
            else (wt.path / wt_common_raw)
        ).resolve()
        if wt_common != repo.common_dir:
            info["action"] = "keep"
            info["reasons"].append("foreign-git-owner")
            return info

    age_sec = worktree_age_seconds(wt.path)
    active = is_path_active(wt.path, active_cwds)
    clean = is_worktree_clean(wt.path)
    modified_carry = find_modified_carry_copies(repo.main_path, wt.path)
    merge_status = get_branch_merge_status(
        repo.main_path, wt.branch, default_ref, use_gh=use_gh
    )

    info.update(
        {
            "age_seconds": age_sec,
            "active": active,
            "clean": clean,
            "modified_carry": modified_carry,
            "merge_status": merge_status,
            "size_bytes": du_bytes(wt.path),
        }
    )

    if wt.locked:
        info["reasons"].append(f"locked({wt.lock_reason or 'manual'})")
        return info

    # Full GC safety gate (all 5 conditions + grace period)
    blockers: list[str] = []
    if active:
        blockers.append("active-cwd")
    if not clean:
        blockers.append("dirty")
    if modified_carry:
        blockers.append(f"carry-modified({','.join(modified_carry)})")
    if merge_status not in ("merged", "gone", "pr-merged"):
        blockers.append(merge_status)
    if age_sec < min_age_minutes * 60:
        blockers.append("too-recent")

    if not blockers:
        info["action"] = "full-gc"
        info["reasons"].append(f"clean+{merge_status}")
        info["reclaimable_bytes"] = info["size_bytes"]
        return info

    info["reasons"] = blockers

    # Cold GC gate: unlocked, inactive, older than cold_days
    if not active and age_sec >= cold_days * 86400:
        artifacts = find_cold_artifacts(
            wt.path, include_node_modules=include_node_modules
        )
        if artifacts:
            art_bytes = sum(du_bytes(p) for p in artifacts)
            info["action"] = "cold-gc"
            info["cold_artifacts"] = [str(p) for p in artifacts]
            info["reclaimable_bytes"] = art_bytes
            return info

    if not active and age_sec >= warn_days * 86400 and (
        not clean or bool(modified_carry) or merge_status == "unmerged"
    ):
        info["action"] = "warn-stale"

    return info


def maybe_fetch(repo: RepoInfo) -> None:
    try:
        run_git(repo.main_path, ["fetch", "--prune", "--quiet"], check=False, timeout=15)
    except subprocess.TimeoutExpired:
        log(f"fetch timeout: {repo.main_path}", err=True)


def run_evaluation(args: argparse.Namespace, *, do_gc: bool) -> int:
    roots = [Path(r).expanduser().resolve() for r in (args.root or DEFAULT_ROOTS)]
    repos = discover_repos(roots)
    active_cwds = get_active_cwds()
    if active_cwds is None:
        log("warning: lsof unavailable; treating all worktrees as active", err=True)

    report_worktrees: list[dict[str, Any]] = []
    report_branches: list[dict[str, str]] = []
    reclaimed_total = 0

    for repo in repos:
        if do_gc and getattr(args, "fetch", False):
            maybe_fetch(repo)
        default_ref = resolve_default_ref(repo.main_path)

        linked = [wt for wt in repo.worktrees if not wt.is_main]
        needs_prune = False

        for wt in linked:
            ev = evaluate_worktree(
                repo,
                wt,
                default_ref=default_ref,
                active_cwds=active_cwds,
                cold_days=args.cold_days,
                warn_days=args.warn_days,
                min_age_minutes=args.min_age_minutes,
                include_node_modules=args.include_node_modules,
                use_gh=not args.no_gh,
            )
            report_worktrees.append(ev)

            if not do_gc:
                continue

            action = ev["action"]
            if action == "full-gc":
                if args.dry_run:
                    log(
                        f"[dry-run] full-gc: remove {wt.path} + branch {wt.branch} "
                        f"({human_bytes(ev['reclaimable_bytes'])}, {ev['merge_status']})"
                    )
                else:
                    rm = run_git(
                        repo.main_path,
                        ["worktree", "remove", "--", str(wt.path)],
                        check=False,
                        timeout=WORKTREE_REMOVE_TIMEOUT,
                    )
                    if rm.returncode != 0:
                        log(
                            f"full-gc failed for {wt.path}: {rm.stderr.strip()}",
                            err=True,
                        )
                        continue
                    reclaimed_total += ev["reclaimable_bytes"]
                    if wt.branch and wt.branch not in PROTECTED_BRANCHES:
                        run_git(
                            repo.main_path,
                            ["branch", "-D", "--", wt.branch],
                            check=False,
                        )
                    log(
                        f"full-gc: removed {wt.path} + branch {wt.branch} "
                        f"({human_bytes(ev['reclaimable_bytes'])}, {ev['merge_status']})"
                    )
            elif action == "cold-gc":
                for art_str in ev["cold_artifacts"]:
                    art = Path(art_str)
                    if args.dry_run:
                        log(f"[dry-run] cold-gc: rm -rf {art}")
                    else:
                        art_size = du_bytes(art)
                        shutil.rmtree(art, ignore_errors=False)
                        reclaimed_total += art_size
                        log(f"cold-gc: removed {art} ({human_bytes(art_size)})")
            elif action == "prune":
                needs_prune = True
            elif action == "warn-stale":
                log(
                    f"warn-stale: {wt.path} [{wt.branch}] age={format_age(ev['age_seconds'])} "
                    f"size={human_bytes(ev['size_bytes'])} blockers={','.join(ev['reasons'])}"
                )

        if do_gc and needs_prune:
            if args.dry_run:
                log(f"[dry-run] prune: {repo.main_path}")
            else:
                run_git(repo.main_path, ["worktree", "prune"], check=False)
                log(f"prune: {repo.main_path}")

        if not args.no_branches:
            # Refresh worktree list after removals so removed branches are not double-counted
            refreshed = RepoInfo(
                main_path=repo.main_path,
                common_dir=repo.common_dir,
                worktrees=list_worktrees(repo.main_path),
            )
            for branch, reason in find_orphan_merged_branches(refreshed, default_ref):
                report_branches.append(
                    {"repo": str(repo.main_path), "branch": branch, "reason": reason}
                )
                if not do_gc:
                    continue
                if args.dry_run:
                    log(f"[dry-run] branch-gc: delete {branch} in {repo.main_path} ({reason})")
                else:
                    flag = "-d" if reason == "merged" else "-D"
                    res = run_git(
                        repo.main_path, ["branch", flag, "--", branch], check=False
                    )
                    if res.returncode == 0:
                        log(f"branch-gc: deleted {branch} in {repo.main_path} ({reason})")

    if getattr(args, "json", False):
        print(
            json.dumps(
                {
                    "repos_scanned": len(repos),
                    "worktrees": report_worktrees,
                    "orphan_branches": report_branches,
                    "reclaimed_bytes": reclaimed_total,
                },
                indent=2,
                ensure_ascii=False,
            )
        )
        return 0

    if not do_gc:
        print(f"Scanned {len(repos)} git repos ({len(report_worktrees)} linked worktrees)")
        if report_worktrees:
            print("")
            for ev in report_worktrees:
                age = format_age(ev["age_seconds"]) if "age_seconds" in ev else "-"
                size = human_bytes(ev.get("size_bytes", 0))
                reasons = ",".join(ev["reasons"])
                print(
                    f"  [{ev['action']:10}] {size:>7}  age={age:>6}  "
                    f"{ev['path']}  ({ev['branch']})  {reasons}"
                )
                for art in ev["cold_artifacts"]:
                    print(f"               artifact: {art}")
        if report_branches:
            print("")
            print(f"Orphan merged/gone local branches ({len(report_branches)}):")
            for item in report_branches:
                print(f"  [{item['reason']:6}] {item['branch']}  ({item['repo']})")
        total_rec = sum(ev.get("reclaimable_bytes", 0) for ev in report_worktrees)
        if total_rec > 0:
            print(f"\nReclaimable now: {human_bytes(total_rec)}")
    elif reclaimed_total > 0:
        log(f"total reclaimed: {human_bytes(reclaimed_total)}")

    return 0


def add_common_args(parser: argparse.ArgumentParser) -> None:
    parser.add_argument(
        "--root",
        action="append",
        help="Root directory to scan (repeatable; defaults to ~/Works and ~/Projects)",
    )
    parser.add_argument(
        "--cold-days",
        type=float,
        default=3.0,
        help="Days of inactivity before Cold GC removes ignored build caches (default: 3)",
    )
    parser.add_argument(
        "--warn-days",
        type=float,
        default=14.0,
        help="Days of inactivity before logging stale dirty worktrees (default: 14)",
    )
    parser.add_argument(
        "--min-age-minutes",
        type=float,
        default=60.0,
        help="Minimum age in minutes before Full GC can remove a worktree (default: 60)",
    )
    parser.add_argument(
        "--include-node-modules",
        action="store_true",
        help="Also remove gitignored node_modules during Cold GC",
    )
    parser.add_argument(
        "--no-branches",
        action="store_true",
        help="Skip orphan merged/gone local branch cleanup",
    )
    parser.add_argument(
        "--no-gh",
        action="store_true",
        help="Skip GitHub CLI (gh) squash-merge PR check",
    )
    parser.add_argument("--json", action="store_true", help="Output JSON summary")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Inspect and safely garbage-collect git worktrees, caches, and merged branches."
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_status = sub.add_parser("status", help="Show linked worktrees and GC plan")
    add_common_args(p_status)

    p_gc = sub.add_parser("gc", help="Run Cold GC, Safe Full GC, and branch cleanup")
    add_common_args(p_gc)
    p_gc.add_argument(
        "--dry-run", action="store_true", help="Print actions without deleting anything"
    )
    p_gc.add_argument(
        "--fetch",
        action="store_true",
        help="Run git fetch --prune (15s timeout) before checking merge/gone status",
    )

    args = parser.parse_args()
    return run_evaluation(args, do_gc=(args.command == "gc"))


if __name__ == "__main__":
    raise SystemExit(main())
