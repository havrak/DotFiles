
"""
Open WebUI Tool: scoped read/search/patch access to technical codebases, any number
of projects, one tool registration, Linux and Windows.

Paste into Open WebUI -> Workspace -> Tools (class Tools below), enable it on a
model, and it exposes:

  project_root()      - inspect candidate paths: which one is valid here
  project_state()     - git status + diff; the model's staleness detector
  list_dir()          - shallow directory listing, deny-list aware
  read_file()         - file contents, optionally a line range
  search()            - regex search over text files, deny-list aware
  patch()             - exact-match replace; FAILS LOUDLY on mismatch
  write_new_file()    - create a file that must not already exist
  append_to_file()    - append (useful for logs / bib entries)

TOKEN COST
----------
The expensive calls are project_state (diffs) and read_file (whole files).
project_state defaults to mode="hunks", which returns changed line ranges only -
a few hundred tokens - and is the intended first call before editing. Follow it
with read_file on just those ranges. Request a full diff only when the hunk
summary is genuinely ambiguous.

MULTI-MACHINE BUILDS
--------------------
`project` is a STRING holding one absolute path, or several separated by commas:

    project="/home/havrak/prog/projects/diploma-thesis,C:/Users/kryst/Documents/Thesis"

When several are given, the tool selects the first that exists as a directory ON THE
CURRENT OS and reports which one it chose. This is what makes a shared chat survive
switching between Linux and Windows: the model passes all candidates every call and
never has to remember which machine it is on. Nothing is cached between calls.

The single `str` type is deliberate. A Union[str, list] hint makes Open WebUI's
tool-schema generation brittle, so the list is encoded in a string instead. File
paths containing commas are not supported; neither of the two paths here has one.

If no candidate is valid, the error lists every candidate tested, this OS, and the
configured defaults, so the mismatch is obvious.

A system prompt can DESCRIBE these paths but cannot set them. Put both paths in the
prompt and instruct the model to pass both on every call.

No execution, no sandbox. MATLAB is never run here; this is text in, text out.
"""

import fnmatch
import json
import os
import platform
import re
import subprocess
import time
from pathlib import Path

# --------------------------------------------------------------------------- #
# Configuration
# --------------------------------------------------------------------------- #

# Used only when a call omits `project` entirely, keyed by platform.system().
DEFAULT_PROJECT_ROOTS = {
    "Linux": "/home/havrak/",
    "Windows": r"C:\Users\kryst",
}

DEFAULT_DENY_DIRS = [
    ".git",
    "node_modules",
    "__pycache__",
    ".venv",
    "venv",
    # Large data / outputs
    "data",
    "datasets",
    "raw",
    "output",
    "outputs",
    "results",
    "runs",
    "scratch",
    "tmp",
    "logs",
    # MATLAB session garbage
    "slprj",
    "codegen",
    # CST artifacts
    "CST_Results",
    "Result",
    "Cache",
    "Temp",
    ".ssh",
    ".cache",
    ".gnupg",
    ".aws",
    ".kube",
    ".password-store",
]

DEFAULT_DENY_GLOBS = [
    "*.mat",
    "*.matb",
    "*.cst",
    "*.cstpart",
    "*.mod",
    "*.par",
    "*.dat",
    "*.bin",
    "*.h5",
    "*.hdf5",
    "*.npy",
    "*.npz",
    "*.pkl",
    "*.zip",
    "*.7z",
    "*.tar",
    "*.gz",
    "*.pdf",
    "*.png",
    "*.jpg",
    "*.jpeg",
    "*.svg",
    "*.tif",
    "*.eps",
    "*.exe",
    "*.dll",
    "*.so",
    "*.dylib",
    "*.slxc",
    "*.asv",
    "id_rsa",
    "id_rsa.*",
    "id_ed25519",
    "id_ed25519.*",
    "*.pem",
    "*.key",
    "*.p12",
    "*.pfx",
    ".netrc",
    ".git-credentials",
    "known_hosts",
]

# Extensions that search() will read. CSV deliberately excluded: data, not source.
SEARCHABLE_EXT = {
    ".lua",
    ".m",
    ".py",
    ".md",
    ".txt",
    ".json",
    ".toml",
    ".yaml",
    ".yml",
    ".tex",
    ".bib",
    ".typ",
    ".sty",
    ".cls",
    ".cvs",
    ".c",
    ".h",
    ".cpp",
    ".hpp",
    ".vba",
    ".bas",
    ".cfg",
    ".ini",
    ".sh",
    ".fish",
    ".ps1",
    ".bat",
    "",  # extensionless files (Makefile, etc.)
}

MAX_READ_CHARS = 40000
MAX_SEARCH_HITS = 80
MAX_DIFF_CHARS = 20000
MAX_SEARCH_SECONDS = 10.0    # wall-clock budget for the reading phase
PREFLIGHT_SECONDS = 2.0      # budget for the cheap pre-count walk
MAX_PREFILTER_FILES = 50     # N: candidate files above which recursion is refused
TIMEOUT_CHECK_EVERY = 4096   # lines between deadline re-checks inside one file

# Default cap for mode="hunks". A hunk summary is a few hundred chars per file;
# this is only a guard against a pathological tree-wide reformat.
MAX_HUNK_CHARS = 4000

CHECKPOINT_REF = "refs/owui/last-seen"


# --------------------------------------------------------------------------- #
# Platform + root resolution
# --------------------------------------------------------------------------- #


def _os_key() -> str:
    """platform.system() normalised to our config keys: 'Linux' / 'Windows' / 'Darwin'."""
    s = platform.system()
    if s.lower().startswith("win"):
        return "Windows"
    if s.lower().startswith("linux"):
        return "Linux"
    if s.lower().startswith("darwin"):
        return "Darwin"
    return s


def _split_candidates(project: str) -> list[str]:
    """Split the comma-separated `project` string into non-empty path strings."""
    if not project or not isinstance(project, str):
        return []
    parts = []
    for raw in project.split(","):
        s = raw.strip().strip('"').strip("'")
        if s:
            parts.append(s)
    return parts


def _resolve_root(project: str = "") -> tuple[Path, str, list[str]]:
    """
    Choose a project root valid on this machine.

    Returns (root, how_it_was_chosen, all_candidates_tested).
    Raises RuntimeError with the full candidate list when nothing matches.
    """
    candidates = _split_candidates(project)
    source = "project argument"

    if not candidates:
        default = DEFAULT_PROJECT_ROOTS.get(_os_key(), "")
        if not default:
            configured = (
                "; ".join(f"{k}: {v}" for k, v in DEFAULT_PROJECT_ROOTS.items())
                or "(none)"
            )
            raise RuntimeError(
                f"No project path given and no default configured for {_os_key()}. "
                f"Pass project='...' with your candidate paths. Configured defaults — {configured}"
            )
        candidates = [default]
        source = f"DEFAULT_PROJECT_ROOTS[{_os_key()}]"

    tested: list[str] = []
    for raw in candidates:
        expanded = os.path.expandvars(os.path.expanduser(raw))
        p = Path(expanded)
        tested.append(f"{raw}  ->  {p}")

        if not p.is_absolute():
            continue  # relative paths are never accepted; try the next candidate

        if p.is_dir():
            chosen = p.resolve()
            if len(candidates) == 1:
                how = f"{source}: '{raw}'"
            else:
                how = f"{source}: picked '{raw}' from {len(candidates)} candidates"
            return chosen, how, tested

    configured = (
        "; ".join(f"{k}: {v}" for k, v in DEFAULT_PROJECT_ROOTS.items()) or "(none)"
    )
    raise RuntimeError(
        "No valid project directory on this " + _os_key() + " machine.\n"
        "Candidates tested:\n  " + "\n  ".join(tested) + "\n"
        "Pass project='pathA,pathB' listing your paths for every machine. "
        f"Configured defaults — {configured}"
    )


def _is_denied(path: Path, root: Path) -> bool:
    """True if under a denied directory or matching a denied glob."""
    try:
        rel_parts = path.relative_to(root).parts
    except ValueError:
        return False  # not deny-listed; it is a path-resolution problem
    for part in rel_parts[:-1]:
        low = part.lower()
        for d in DEFAULT_DENY_DIRS:
            if fnmatch.fnmatch(low, d.lower()):
                return True
    name = path.name.lower()
    return any(fnmatch.fnmatch(name, g.lower()) for g in DEFAULT_DENY_GLOBS)


def _safe_join(root: Path, rel: str) -> Path:
    """Resolve rel under root, refusing traversal outside root."""
    p = (root / rel).resolve() if not Path(rel).is_absolute() else Path(rel).resolve()
    try:
        p.relative_to(root)
    except ValueError:
        raise ValueError(f"Path '{rel}' escapes the project root {root}")
    return p


def _run_git(root: Path, *args: str, timeout: int = 20) -> tuple[int, str]:
    """Run a git command; return (rc, combined output). Never raises."""
    try:
        proc = subprocess.run(
            ["git", "-C", str(root), *args],
            capture_output=True,
            text=True,
            timeout=timeout,
            encoding="utf-8",
            errors="replace",
        )
        out = (proc.stdout or "") + (proc.stderr or "")
        return proc.returncode, out.strip()
    except FileNotFoundError:
        return (
            127,
            "git not found on this system (is it on PATH for the Open WebUI process?)",
        )
    except subprocess.TimeoutExpired:
        return 124, f"git {' '.join(args)} timed out"
    except Exception as exc:  # noqa: BLE001
        return 1, f"git error: {exc}"


def _truncate(text: str, limit: int, note: str) -> str:
    if len(text) <= limit:
        return text
    return (
        text[:limit]
        + f"\n\n... [truncated, {len(text) - limit} chars omitted — {note}]"
    )


def _root_banner(root: Path, how: str) -> str:
    """One line the model sees in every response, so an OS switch is visible."""
    return f"[root: {root}  |  os: {_os_key()}  |  {how}]"


def _glob_to_regex(glob: str) -> str:
    """
    Translate a relative-POSIX glob into a regex body.

    '**/' -> zero or more leading directory levels, so '**/*.py' also matches 'x.py'
    '**'  -> anything, including '/',  so 'tests/**' covers the whole subtree
    '*'   -> anything except '/'       (stays inside one path segment)
    '?'   -> one char except '/'
    """
    pat = re.escape(glob.replace("\\", "/"))
    pat = pat.replace(r"\*\*/", r"(?:.*/)?")
    pat = pat.replace(r"\*\*", r".*")
    pat = pat.replace(r"\*", r"[^/]*")
    pat = pat.replace(r"\?", r"[^/]")
    return pat + r"\Z"


def _glob_match(glob: str, rel_posix: str) -> bool:
    """
    Case-insensitive glob match of `rel_posix` (a file path relative to the project
    root, forward slashes) against `glob`.

    Backwards compatible with the old filename-only behaviour: a glob with no
    separator is matched against the basename only, so '*.py' still means 'any .py
    file at any depth'. A glob containing '/' is matched against the whole relative
    path, which is what makes folder patterns work: 'src/*.py', '**/test_*.py',
    'tests/**'.
    """
    g = glob.strip().replace("\\", "/").lower()
    while g.startswith("./"):
        g = g[2:]
    if not g:
        return True
    rel = rel_posix.replace("\\", "/").lower()
    if "/" not in g:
        return fnmatch.fnmatchcase(rel.rsplit("/", 1)[-1], g)
    return re.match(_glob_to_regex(g), rel) is not None

def _candidate_files(
    root: Path, base: Path, depth: int, glob: str, deadline: float, cap: int
) -> tuple[list[Path], bool, bool]:
    """
    List the files a search would touch WITHOUT opening (or even stat-ing) any.

    Returns (files, over_cap, timed_out). The walk aborts the moment `cap` files are
    exceeded, so an over-cap tree costs a few dozen directory entries instead of a
    full recursive traversal. `timed_out` means the deadline expired mid-walk, which
    the caller treats like over_cap: the tree is too big to recurse into.
    """
    found: list[Path] = []
    timed_out = False
    for dirpath, dirnames, filenames in os.walk(base):
        if time.monotonic() > deadline:
            timed_out = True
            break
        d = Path(dirpath)
        level = len(d.relative_to(base).parts)
        if depth and level >= depth - 1:      # depth=1 -> root files only
            dirnames[:] = []
        else:
            dirnames[:] = [n for n in dirnames if not _is_denied(d / n, root)]
        dirnames.sort()
        for fn in sorted(filenames):
            fpath = d / fn
            if _is_denied(fpath, root):
                continue
            rel = fpath.relative_to(root).as_posix()
            if glob and not _glob_match(glob, rel):
                continue
            if fpath.suffix.lower() not in SEARCHABLE_EXT:
                continue
            found.append(fpath)
            if len(found) > cap:
                return found, True, timed_out
    return found, False, timed_out


def _subdir_hint(root: Path, base: Path, limit: int = 12) -> str:
    """Immediate subdirectory names, so the model can retry with path=<one of these>."""
    try:
        names = sorted(
            p.name for p in base.iterdir() if p.is_dir() and not _is_denied(p, root)
        )
    except OSError:
        return ""
    if not names:
        return ""
    shown = ", ".join(f"'{n}'" for n in names[:limit])
    more = f" (+{len(names) - limit} more)" if len(names) > limit else ""
    return shown + more

_PROJECT_DOC = (
    "One absolute path, or several absolute paths for different machines separated "
    "by commas, e.g. "
    "'/home/havrak/prog/,C:/Users/kryst/Documents/prog'. "
    "With several, the tool picks the first that exists on the current OS. Pass all "
    "of them on every call so a chat keeps working after switching machines."
)


def _filtered_status(root: Path) -> str:
    """
    git status --short with deny-listed files removed.

    Untracked binaries, data archives and CST artefacts would otherwise appear on
    every call, costing tokens and carrying no information the model can act on.
    """
    rc, raw = _run_git(root, "status", "--short", "--untracked-files=normal")
    if rc != 0 or not raw:
        return "(clean working tree)"

    kept: list[str] = []
    hidden = 0
    for line in raw.splitlines():
        if not line.strip():
            continue
        # porcelain format: XY<space>path, with renames as "old -> new"
        rel = line[3:].strip() if len(line) > 3 else line.strip()
        if "->" in rel:
            rel = rel.split("->")[-1].strip()
        rel = rel.strip('"')
        try:
            if _is_denied(_safe_join(root, rel), root):
                hidden += 1
                continue
        except (ValueError, OSError):
            pass
        kept.append(line)

    if not kept:
        suffix = f", {hidden} deny-listed file(s) hidden" if hidden else ""
        return f"(clean working tree{suffix})"
    body = "\n".join(kept)
    if hidden:
        body += f"\n({hidden} deny-listed file(s) hidden)"
    return body


def _diff_hunks(root: Path, base: str, path: str, limit: int) -> str:
    """
    Summarise a diff as changed line ranges per file, without the diff bodies.

    Parses unified-diff hunk headers (@@ -a,b +c,d @@) and reports the new-file
    range plus a short hint taken from the hunk context line. This is two orders
    of magnitude cheaper than the full diff and is enough to decide which ranges
    to read before editing.
    """
    args = ["diff", "--unified=0", base]
    if path:
        args += ["--", path]
    rc, body = _run_git(root, *args)
    if rc != 0:
        return f"(git diff failed: {body.strip()[:200]})"
    if not body.strip():
        return ""

    out: list[str] = []
    current = ""
    hunk_rx = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@ ?(.*)$")

    for line in body.splitlines():
        if line.startswith("+++ b/"):
            # git appends a tab to the filename when the path contains spaces
            current = line[6:].rstrip("\t").rstrip()
            continue
        if line.startswith("---") or line.startswith("diff --git"):
            continue
        match = hunk_rx.match(line)
        if match and current:
            old_start = int(match.group(1))
            old_count = int(match.group(2)) if match.group(2) else 1
            new_start = int(match.group(3))
            new_count = int(match.group(4)) if match.group(4) else 1
            hint = match.group(5).strip()[:70]

            if new_count == 0:
                out.append(
                    f"{current}: deleted lines {old_start}-{old_start + old_count - 1}  {hint}".rstrip()
                )
            elif old_count == 0:
                out.append(f"{current}: inserted at {new_start}  {hint}".rstrip())
            else:
                out.append(
                    f"{current}:{new_start}-{new_start + new_count - 1}  {hint}".rstrip()
                )

    if not out:
        return "(diff present but no hunk headers parsed)"
    return _truncate("\n".join(out), limit, "pass a path to project_state to narrow it")


# --------------------------------------------------------------------------- #
# The Open WebUI Tool
# --------------------------------------------------------------------------- #


class Tools:

    # -- tool 1: inspect --------------------------------------------------- #

    async def project_root(self, project: str = "") -> str:
        f"""
        Report which candidate path is valid here, and whether it is a git repo.

        Call this first in a conversation and after switching machines. Rarely
        needed afterwards - project_state shows the root in its banner too.

        :param project: {_PROJECT_DOC}
        :return: JSON with the chosen root, how it was chosen, all candidates and
                 whether each exists here, the current OS, and git presence.
        """
        candidates_tested: list[str] = []
        try:
            root, how, candidates_tested = _resolve_root(project)
            resolved_ok = True
            error = ""
        except RuntimeError as exc:
            root = None
            how = ""
            resolved_ok = False
            error = str(exc)

        payload = {
            "current_os": _os_key(),
            "platform": platform.system(),
            "configured_defaults": DEFAULT_PROJECT_ROOTS,
            "candidates": candidates_tested,
            "resolved_ok": resolved_ok,
        }

        if resolved_ok and root is not None:
            rc, _ = _run_git(root, "rev-parse", "--is-inside-work-tree")
            payload.update(
                {
                    "root": str(root),
                    "chosen_via": how,
                    "is_git_repo": rc == 0,
                    "checkpoint_ref": CHECKPOINT_REF,
                    "python": platform.python_version(),
                }
            )
        else:
            payload["error"] = error

        return json.dumps(payload, indent=2)

    # -- tool 2: the staleness detector ------------------------------------ #

    async def project_state(
        self,
        project: str = "",
        mode: str = "hunks",
        path: str = "",
        update_checkpoint: bool = False,
        max_diff_chars: int = MAX_DIFF_CHARS,
    ) -> str:
        """
        Report what has changed in the project since you last looked.

        USE THIS BEFORE PROPOSING ANY EDIT. It is how you avoid re-suggesting
        changes the user already applied. An empty result means nothing changed -
        do not re-propose earlier work.

        Pick the cheapest mode that answers your question:

          "hunks"      (default) changed line ranges only, ~50 tokens per file.
                       Follow with read_file on just those ranges.
          "status"     filenames only, no diff. Cheapest possible check.
          "checkpoint" full diff vs the checkpoint ref. Expensive - only when the
                       hunk summary is genuinely ambiguous.
          "head"       full diff vs the last commit.

        :param project: {_PROJECT_DOC}
        :param mode: "hunks" | "status" | "checkpoint" | "head" (see above)
        :param path: Optional path filter, e.g. "feasibility study/simulations/MATLAB".
                     Strongly recommended when you know which area changed: it keeps
                     both the status line and the diff to that subtree.
        :param update_checkpoint: Move the checkpoint ref to HEAD after reporting.
                     Call with true at the END of a turn in which you reviewed code.
        :param max_diff_chars: Cap on returned diff length (mode=checkpoint/head).
        :return: Formatted status + diff or hunk summary.
        """
        try:
            root, how, _ = _resolve_root(project)
        except RuntimeError as exc:
            return f"ERROR: {exc}"

        rc, _ = _run_git(root, "rev-parse", "--is-inside-work-tree")
        if rc != 0:
            return (
                f"Not a git repository: {root}. Run `git init` there to enable "
                "change tracking, or use read_file/search only."
            )

        parts = [f"== project ==\n{_root_banner(root, how)}"]
        parts.append("== git status --short ==\n" + _filtered_status(root))

        mode = (mode or "hunks").lower()
        label_path = f" (path={path})" if path else ""

        # Resolve the comparison base for the modes that need one
        base = ""
        base_label = ""
        if mode in ("checkpoint", "head", "hunks"):
            if mode == "head":
                base, base_label = "HEAD", "HEAD"
            else:
                rc_ref, _ = _run_git(
                    root, "rev-parse", "--verify", "--quiet", CHECKPOINT_REF
                )
                if rc_ref != 0:
                    base, base_label = "HEAD", "HEAD (no checkpoint yet)"
                else:
                    base, base_label = CHECKPOINT_REF, "last checkpoint"

        if mode == "status":
            pass

        elif mode == "hunks":
            summary = _diff_hunks(root, base, path, MAX_HUNK_CHARS)
            if summary:
                parts.append(
                    f"== changed ranges since {base_label}{label_path} ==\n"
                    + summary
                    + "\n\nRead those ranges with read_file before editing. "
                    "Use mode='checkpoint' only if this is not enough."
                )
            else:
                parts.append(
                    "== changes ==\n(none - working tree matches; do not "
                    "re-suggest edits from earlier turns)"
                )

        else:  # checkpoint | head, full diff
            args = ["diff", base]
            if path:
                args += ["--", path]
            rc_s, stat = _run_git(
                root, "diff", base, "--stat", *(args[-2:] if path else [])
            )
            rc_b, body = _run_git(root, *args)
            text = (stat + "\n\n" + body).strip() if rc_s == 0 and rc_b == 0 else ""
            if text:
                parts.append(
                    "== changes since "
                    + base_label
                    + label_path
                    + " ==\n"
                    + _truncate(
                        text,
                        max_diff_chars,
                        "use mode='hunks' or read_file on specific files",
                    )
                )
            else:
                parts.append(
                    "== changes ==\n(none - working tree matches; do not "
                    "re-suggest edits from earlier turns)"
                )

        if update_checkpoint:
            rc_c, out_c = _run_git(root, "update-ref", CHECKPOINT_REF, "HEAD")
            if rc_c == 0:
                parts.append(
                    f"== checkpoint updated ==\n{CHECKPOINT_REF} now -> HEAD"
                    "\n(Untracked/new files still appear under status.)"
                )
            else:
                parts.append(f"== checkpoint update FAILED ==\n{out_c}")

        return "\n\n".join(parts)

    # -- tool 3: navigation ------------------------------------------------ #

    async def list_dir(self, project: str = "", path: str = ".", depth: int = 2) -> str:
        """
        List a project directory tree, skipping large data and build directories.

        Use this once to orient yourself in an unfamiliar codebase. If you already
        know the file you need, go straight to search() or read_file() - a listing
        costs several hundred tokens.

        :param project: {_PROJECT_DOC}
        :param path: Directory relative to the project root. Default is the root.
        :param depth: How many levels to descend (1-4). Default 2.
        :return: Indented tree with file sizes in bytes.
        """
        try:
            root, how, _ = _resolve_root(project)
            target = _safe_join(root, path)
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"
        if not target.is_dir():
            return f"ERROR: '{path}' is not a directory in {root}."

        depth = max(1, min(int(depth), 4))
        lines: list[str] = [_root_banner(root, how), ""]

        def walk(d: Path, level: int, prefix: str):
            if level > depth:
                return
            try:
                entries = sorted(
                    d.iterdir(), key=lambda p: (p.is_file(), p.name.lower())
                )
            except PermissionError:
                lines.append(prefix + "[permission denied]")
                return
            for entry in entries:
                if _is_denied(entry, root):
                    continue
                if entry.is_dir():
                    lines.append(f"{prefix}{entry.name}/")
                    walk(entry, level + 1, prefix + "  ")
                else:
                    try:
                        size = entry.stat().st_size
                    except OSError:
                        size = -1
                    lines.append(f"{prefix}{entry.name}  ({size} B)")

        walk(target, 1, "")
        if len(lines) <= 2:
            return f"'{path}' is empty or fully filtered by the deny-list."
        return _truncate("\n".join(lines), MAX_READ_CHARS, "raise depth selectively")

    # -- tool 4: reading --------------------------------------------------- #

    async def read_file(
        self, path: str, project: str = "", start_line: int = 1, end_line: int = 0
    ) -> str:
        """
        Read a text file, optionally a specific line range.

        Always re-read the exact region before editing it: your memory of the file
        may be stale. For files over ~200 lines prefer a range - pair this with
        project_state(mode='hunks') to read only what changed.

        :param path: File path relative to the project root. Forward slashes work on
                     both Linux and Windows.
        :param project: {_PROJECT_DOC}
        :param start_line: First line to return (1-indexed).
        :param end_line: Last line to return (0 = to end of file).
        :return: File contents with line numbers.
        """
        try:
            root, how, _ = _resolve_root(project)
            target = _safe_join(root, path)
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"
        if not target.is_file():
            return f"ERROR: '{path}' does not exist in {root}."
        if _is_denied(target, root):
            return (
                f"ERROR: '{path}' is deny-listed (large data or binary artifact). "
                "If you truly need it, ask the user to paste the relevant excerpt."
            )

        try:
            text = target.read_text(encoding="utf-8", errors="replace")
        except Exception as exc:  # noqa: BLE001
            return f"ERROR reading '{path}': {exc}"

        lines = text.splitlines()
        total = len(lines)
        s = max(1, int(start_line))
        e = total if not end_line else min(int(end_line), total)
        if s > total:
            return f"ERROR: start_line {s} beyond end of file ({total} lines)."

        shown = lines[s - 1 : e]
        numbered = "\n".join(f"{i + s:5d} | {ln}" for i, ln in enumerate(shown))
        header = f"{path}  [lines {s}-{e} of {total}]"
        body = _truncate(
            numbered,
            MAX_READ_CHARS,
            f"read a narrower range, e.g. start_line={s}, end_line={s + 400}",
        )
        return f"{_root_banner(root, how)}\n{header}\n{body}"

    # -- tool 5: search ---------------------------------------------------- #

    def search(
        self,
        pattern: str,
        project: str = "",
        glob: str = "",
        max_hits: int = MAX_SEARCH_HITS,
        case_sensitive: bool = False,
        path: str = "",
        depth: int = 0,
    ) -> str:
        """
        Recursively search file contents with a regular expression.

        The cheapest way to locate an identifier. Use it before read_file whenever
        you do not already know the line number.

        SAFETY RAILS - a recursive search is never allowed to run unbounded:
          * If more than MAX_PREFILTER_FILES (=50) files would be searched below
            `path`, the recursive walk is REFUSED. Only the current directory is
            searched instead, and a NOTICE line says so. Do not argue with the
            NOTICE: re-run with path=<subdir> naming the branch you actually need.
          * If the current directory alone has more than 50 matching files, all of
            them are searched anyway.
          * The whole call is time-boxed to MAX_SEARCH_SECONDS (=10s). On timeout
            you get the partial hits plus a NOTICE saying results are INCOMPLETE.

        :param pattern: Python-style regular expression, e.g. "def .*reflection".
        :param project: {_PROJECT_DOC}
        :param glob: Filename or path filter, matched case-insensitively.
            - No separator: matched against the FILENAME only, at any depth,
              e.g. "*.m", "*.lua".
            - With "/": matched against the path relative to the project root, so
              folder patterns work: "src/*.py", "**/*.py", "**/test_*.py",
              "tests/**". "*" and "?" stay inside one directory level; "**" crosses.
            The deny-list still applies: excluded extensions (*.csv, *.mat, ...)
            are never searched even if the glob matches them.
        :param max_hits: Maximum matching lines to return (default 80, capped 500).
        :param case_sensitive: Default false.
        :param path: Subdirectory to search under, relative to the project root.
                     Default "" = the project root. Prefer naming a subdirectory
                     over searching everything.
        :param depth: How many levels to descend below `path`.
                      0 = no limit (default), 1 = files directly in `path` only,
                      2 = `path` plus its immediate subdirectories, and so on.
        :return: matching lines as path:line: text, or a message if none found.
                 Paths are always relative to the PROJECT ROOT, even when `path`
                 scopes the search. A trailing line reports files/lines/second/
                 scope, which is the cheapest way to tell a miss from a cut-off.
        """
        try:
            root, how, _ = _resolve_root(project)
            base = _safe_join(root, path) if path.strip() else root
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"

        if not base.is_dir():
            return f"ERROR: '{path}' is not a directory in {root}."

        # _is_denied() only inspects a path's PARENTS, so a deny-listed target
        # directory (e.g. path="data") would otherwise be walked in full.
        for part in base.relative_to(root).parts:
            if any(
                fnmatch.fnmatch(part.lower(), d.lower()) for d in DEFAULT_DENY_DIRS
            ):
                return (
                    f"ERROR: '{path}' is deny-listed (large data or build directory). "
                    "Search a source directory instead."
                )

        try:
            rx = re.compile(pattern, 0 if case_sensitive else re.IGNORECASE)
        except re.error as exc:
            return f"ERROR: invalid regex '{pattern}': {exc}"

        try:
            max_hits = max(1, min(int(max_hits), 500))
            depth = max(0, int(depth))
        except (TypeError, ValueError):
            return "ERROR: max_hits and depth must be integers."

        started = time.monotonic()
        notice = ""

        # --- rail 1: pre-count before reading a single byte --------------- #
        was_recursive = depth != 1
        candidates, over_cap, pre_timed_out = _candidate_files(
            root,
            base,
            depth,
            glob,
            started + PREFLIGHT_SECONDS,
            MAX_PREFILTER_FILES,
        )
        depth_forced = over_cap or pre_timed_out

        if depth_forced:
            # Too big to recurse: collapse to the current directory and take
            # whatever is there. cap=1_000_000 = "search them all" - the 10s
            # deadline, not the cap, is the limiter for this pass.
            depth = 1
            candidates, _, _ = _candidate_files(
                root,
                base,
                1,
                glob,
                time.monotonic() + PREFLIGHT_SECONDS,
                1_000_000,
            )
            if was_recursive:
                notice += (
                    f"NOTICE: '{path or '.'}' has more than {MAX_PREFILTER_FILES} "
                    "searchable files below it, so the recursive walk was REFUSED "
                    f"and only the current directory was searched "
                    f"({len(candidates)} files). Re-run with path=<subdir> to search "
                    "one branch on purpose.\n"
                )
            else:
                notice += (
                    f"NOTICE: the current directory alone has more than "
                    f"{MAX_PREFILTER_FILES} searchable files; all "
                    f"{len(candidates)} were searched. Add a glob= like '*.lua' to "
                    "cut this down.\n"
                )
            subdirs = _subdir_hint(root, base)
            if subdirs:
                notice += f"  -> Subdirectories here: {subdirs}\n"

        candidates.sort(key=lambda p: p.relative_to(root).as_posix())

        # --- the reading phase, hard-capped by the wall clock ------------- #
        deadline = time.monotonic() + MAX_SEARCH_SECONDS
        hits: list[str] = []
        scanned = 0
        files_scanned = 0
        timed_out = False

        for fpath in candidates:
            if time.monotonic() > deadline:
                timed_out = True
                break
            rel = fpath.relative_to(root).as_posix()
            try:
                if fpath.stat().st_size > 2_000_000:
                    continue
                files_scanned += 1
                with fpath.open("r", encoding="utf-8", errors="replace") as fh:
                    for n, line in enumerate(fh, 1):
                        scanned += 1
                        if (
                            scanned % TIMEOUT_CHECK_EVERY == 0
                            and time.monotonic() > deadline
                        ):
                            timed_out = True
                            break
                        if rx.search(line):
                            hits.append(f"{rel}:{n}: {line.rstrip()[:300]}")
                            if len(hits) >= max_hits:
                                break
            except (OSError, UnicodeError):
                continue
            if timed_out or len(hits) >= max_hits:
                break

        elapsed = time.monotonic() - started
        if timed_out:
            notice += (
                f"NOTICE: search TIMED OUT after {elapsed:.1f}s "
                f"({MAX_SEARCH_SECONDS:.0f}s budget) - results are INCOMPLETE. "
                "Scope with path=, depth=1, or a tighter glob/pattern.\n"
            )

        banner = _root_banner(root, how)
        scope = (
            f"path='{path or '.'}', depth={'all' if depth == 0 else depth}, "
            f"glob={glob or '*'}"
        )
        footer = (
            f"({files_scanned} files / {scanned} lines scanned, "
            f"{elapsed:.1f}s, {scope})"
        )

        if not hits:
            return f"{banner}\n{notice}No matches for /{pattern}/ {footer}"
        return (
            banner
            + "\n"
            + notice
            + _truncate(
                "\n".join(hits),
                MAX_READ_CHARS,
                "narrow with path=, depth=, or a glob like 'src/*.m'",
            )
            + "\n"
            + footer
        )

    # -- tool 6: editing --------------------------------------------------- #

    async def patch(
        self,
        path: str,
        old_string: str,
        new_string: str,
        project: str = "",
        allow_multiple: bool = False,
    ) -> str:
        """
        Replace an exact block of text in an existing file.

        FAILS if old_string is not found verbatim - that means your view of the file
        is stale. When it happens, call read_file on the path and re-derive the
        edit; do NOT retry the same old_string.

        :param path: File path relative to the project root.
        :param old_string: Exact text to replace, including indentation and line
                     breaks. Keep it as short as is still unique in the file.
        :param new_string: Replacement text. Empty string deletes the block.
        :param project: {_PROJECT_DOC}
        :param allow_multiple: If true and old_string occurs more than once, replace
                     every occurrence. Default false (ambiguous matches are refused).
        :return: One-line confirmation or an instructive ERROR.
        """
        try:
            root, how, _ = _resolve_root(project)
            target = _safe_join(root, path)
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"
        if not target.is_file():
            return f"ERROR: '{path}' does not exist in {root}. Use write_new_file to create it."
        if _is_denied(target, root):
            return (
                f"ERROR: '{path}' is deny-listed and must not be modified by this tool."
            )

        try:
            original = target.read_text(encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            return f"ERROR reading '{path}': {exc}"

        count = original.count(old_string)
        if count == 0:
            hint = ""
            first = old_string.strip().splitlines()[0] if old_string.strip() else ""
            if first:
                near = [
                    f"{i + 1}: {ln}"
                    for i, ln in enumerate(original.splitlines())
                    if first[:40] in ln
                ][:5]
                if near:
                    hint = "\nSimilar lines currently in the file:\n" + "\n".join(near)
            return (
                f"ERROR: old_string not found in '{path}'. Your view of this file is "
                f"STALE. Call read_file(path='{path}') and re-derive the edit."
                f"\nDo not retry the same old_string.{hint}"
            )
        if count > 1 and not allow_multiple:
            return (
                f"ERROR: old_string occurs {count} times in '{path}'. Include more "
                "surrounding context to make it unique, or pass allow_multiple=true "
                "if all occurrences should change."
            )

        updated = (
            original.replace(old_string, new_string)
            if allow_multiple
            else original.replace(old_string, new_string, 1)
        )

        try:
            target.write_text(updated, encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            return f"ERROR writing '{path}': {exc}"

        old_lines = original.splitlines()
        new_lines = updated.splitlines()
        delta = len(new_lines) - len(old_lines)

        # One-line summary only. Echoing the replaced block back costs tokens and
        # tells the model nothing it did not just write.
        return (
            f"{_root_banner(root, how)}\n"
            f"OK: patched '{path}' ({count} replacement(s)). "
            f"Lines: {len(old_lines)} -> {len(new_lines)} ({delta:+d})."
        )

    async def write_new_file(self, path: str, content: str, project: str = "") -> str:
        """
        Create a NEW file. Refuses to overwrite - use patch for existing files.

        :param path: File path relative to the project root. Parent directories must
                     already exist.
        :param content: Full file contents.
        :param project: {_PROJECT_DOC}
        :return: Confirmation or an ERROR.
        """
        try:
            root, how, _ = _resolve_root(project)
            target = _safe_join(root, path)
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"
        if not target.parent.is_dir():
            return (
                f"ERROR: parent directory '{target.parent.relative_to(root)}' does "
                "not exist. Write into an existing directory."
            )
        if target.exists():
            return (
                f"ERROR: '{path}' already exists in {root}. Use patch() to modify "
                "it, after calling read_file to confirm its current contents."
            )
        if _is_denied(target, root):
            return f"ERROR: '{path}' is deny-listed (large data or binary artifact)."

        try:
            target.write_text(content, encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            return f"ERROR creating '{path}': {exc}"

        lines = content.count("\n") + 1
        return (
            f"{_root_banner(root, how)}\n"
            f"OK: created '{path}' ({lines} lines, {len(content)} chars)."
        )

    async def append_to_file(self, path: str, text: str, project: str = "") -> str:
        """
        Append text to an existing file (useful for logs, .bib entries, notes).

        :param path: File path relative to the project root.
        :param text: Text to append. A newline is inserted first if the file does
                     not already end with one.
        :param project: {_PROJECT_DOC}
        :return: Confirmation or an ERROR.
        """
        try:
            root, how, _ = _resolve_root(project)
            target = _safe_join(root, path)
        except (RuntimeError, ValueError) as exc:
            return f"ERROR: {exc}"
        if not target.is_file():
            return (
                f"ERROR: '{path}' does not exist in {root}. Use write_new_file first."
            )
        if _is_denied(target, root):
            return f"ERROR: '{path}' is deny-listed."

        try:
            existing = target.read_text(encoding="utf-8")
            prefix = "" if existing.endswith("\n") or not existing else "\n"
            target.write_text(existing + prefix + text, encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            return f"ERROR appending to '{path}': {exc}"
        return f"{_root_banner(root, how)}\nOK: appended {len(text)} chars to '{path}'."

