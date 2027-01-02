#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyte==0.8.2"]
# ///
"""Times hotfoot and lazygit, and writes the results to the README.

    scripts/bench.py            # build hotfoot, measure, update README.md
    scripts/bench.py --dry-run  # print the table only

Each program runs in a terminal of its own, with an empty home directory and default settings, on a
repository that is generated the same way every time. A time ends when the text that is waited for is
on the screen, not when the program first writes something.
"""

import argparse
import fcntl
import os
import platform
import pty
import re
import select
import shutil
import signal
import statistics
import struct
import subprocess
import sys
import tempfile
import termios
import time
from pathlib import Path

import pyte

ROOT = Path(__file__).resolve().parent.parent
README = ROOT / "README.md"
START, END = "<!-- bench:start -->", "<!-- bench:end -->"

# Few enough changed files for both programs to show them all, with commits below them.
COMMITS, FILES, CHANGED = 20_000, 5_000, 20
COLS, ROWS = 160, 50
TIMEOUT = 30
MARK = re.compile(r"changed line of file (\d+)")

# What a terminal answers when a program asks about it, so that none waits for a reply.
REPLIES = [
    (re.compile(rb"\x1b\[0?c"), b"\x1b[?62;22c"),
    (re.compile(rb"\x1b\[6n"), b"\x1b[1;1R"),
    (re.compile(rb"\x1b\[\?u"), b"\x1b[?0u"),
    (re.compile(rb"\x1b\[\?996n"), b"\x1b[?997;1n"),
    (re.compile(rb"\x1b\[18t"), b"\x1b[8;%d;%dt" % (ROWS, COLS)),
    (re.compile(rb"\x1b\[14t"), b"\x1b[4;%d;%dt" % (ROWS * 16, COLS * 8)),
    (re.compile(rb"\x1b\[>0?q"), b"\x1bP>|bench\x1b\\"),
    (re.compile(rb"\x1b\[\?(\d+)\$p"), b"\x1b[?\\1;0$y"),
    (re.compile(rb"\x1b\]10;\?(?:\x07|\x1b\\)"), b"\x1b]10;rgb:ffff/ffff/ffff\x1b\\"),
    (re.compile(rb"\x1b\]11;\?(?:\x07|\x1b\\)"), b"\x1b]11;rgb:0000/0000/0000\x1b\\"),
]
# Sequences that pyte would print as text.
UNKNOWN = re.compile(
    rb"\x1b[P_^\]].*?(?:\x07|\x1b\\)|\x1b\[[<>=?][0-9;]*[a-zA-Z]|\x1b\[[0-9;?]*\$[a-z]|\x1b\[[0-9;]* q", re.S
)
PARTIAL = re.compile(rb"\x1b(?:[P_^\]][^\x07]*|\[[0-9;<>=?$ ]*)?\Z", re.S)


def make_repo(path: Path, env: dict[str, str]) -> None:
    subprocess.run(["git", "init", "-q", "-b", "main", path], check=True, env=env)
    out = bytearray()

    def data(text: str) -> None:
        raw = text.encode()
        out.extend(b"data %d\n%s\n" % (len(raw), raw))

    def body(n: int) -> str:
        return "".join(f"line {i} of file {n}\n" for i in range(100))

    names = [f"changed-{n:03}.txt" for n in range(CHANGED)]
    names += [f"src/{n % 100:02}/file-{n:04}.txt" for n in range(CHANGED, FILES)]
    for c in range(1, COMMITS + 1):
        out.extend(b"commit refs/heads/main\n")
        out.extend(f"committer Robin Hale <robin@example.com> {1_700_000_000 + c * 600} +0000\n".encode())
        data(f"feat: change number {c}")
        if c == 1:
            for n, name in enumerate(names):
                out.extend(f"M 100644 inline {name}\n".encode())
                data(body(n))
        else:
            n = CHANGED + c % (FILES - CHANGED)
            out.extend(f"M 100644 inline {names[n]}\n".encode())
            data(body(n) + f"change {c}\n")
    subprocess.run(["git", "fast-import", "--quiet"], input=bytes(out), cwd=path, check=True, env=env)
    subprocess.run(["git", "reset", "-q", "--hard"], cwd=path, check=True, env=env)
    for n in range(CHANGED):
        lines = body(n).splitlines(keepends=True)
        lines[50] = f"changed line of file {n}\n"
        (path / names[n]).write_text("".join(lines))
    subprocess.run(["git", "status", "--short"], cwd=path, check=True, env=env, stdout=subprocess.DEVNULL)


class Session:
    """A program in a terminal, with the time at which each part of its output came."""

    def __init__(self, argv: list[str], cwd: Path, env: dict[str, str]):
        self.screen = pyte.Screen(COLS, ROWS)
        self.stream = pyte.ByteStream(self.screen)
        self.rest = b""
        self.began = time.perf_counter()
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", ROWS, COLS, 0, 0))
            os.chdir(cwd)
            os.execve(argv[0], argv, env)

    def read(self, wait: float) -> tuple[float, bytes] | None:
        if not select.select([self.fd], [], [], wait)[0]:
            return None
        try:
            chunk = os.read(self.fd, 1 << 16)
        except OSError:
            chunk = b""
        at = time.perf_counter()
        if not chunk:
            raise RuntimeError("the program ended:\n" + "\n".join(self.screen.display))
        for asked, reply in REPLIES:
            for found in asked.finditer(chunk):
                os.write(self.fd, found.expand(reply) if asked.groups else reply)
        return at, chunk

    def draw(self, chunk: bytes) -> None:
        raw = UNKNOWN.sub(b"", self.rest + chunk)
        cut = PARTIAL.search(raw)
        self.rest = raw[cut.start():] if cut else b""
        self.stream.feed(raw[: cut.start()] if cut else raw)

    def until(self, shown, since: float) -> float:
        """Milliseconds from `since` until `shown` holds for the screen.

        Output is read as it comes and drawn afterwards, so drawing isn't part of the time.
        """
        end = time.perf_counter() + TIMEOUT
        while time.perf_counter() < end:
            got = self.read(0.05)
            chunks = []
            while got:
                chunks.append(got)
                got = self.read(0.002)
            for at, chunk in chunks:
                self.draw(chunk)
                if shown(self.screen.display):
                    return (at - since) * 1000
        raise RuntimeError("timed out with this on screen:\n" + "\n".join(self.screen.display))

    def settle(self, quiet: float = 0.4) -> None:
        while got := self.read(quiet):
            self.draw(got[1])

    def press(self, key: str) -> float:
        at = time.perf_counter()
        os.write(self.fd, key.encode())
        return at

    def memory(self) -> float:
        """Resident memory in MB, without the git processes it starts."""
        rss = subprocess.run(["ps", "-o", "rss=", "-p", str(self.pid)], capture_output=True, text=True, check=True)
        return int(rss.stdout) / 1024

    def close(self) -> None:
        os.kill(self.pid, signal.SIGKILL)
        os.waitpid(self.pid, 0)
        os.close(self.fd)


def marks(display: list[str]) -> set[str]:
    return set(MARK.findall("\n".join(display)))


def measure(argv: list[str], repo: Path, env: dict[str, str], moves: int) -> tuple[float, list[float], float]:
    s = Session(argv, repo, env)
    try:
        newest = f"change number {COMMITS}"

        def loaded(display: list[str]) -> bool:
            text = "\n".join(display)
            return newest in text and "changed-000.txt" in text

        start = s.until(loaded, s.began)
        s.settle()
        memory = s.memory()
        # The first row can be the folder that holds every file.
        for _ in range(2):
            s.press("j")
            s.settle()
        times = []
        for _ in range(moves):
            before = marks(s.screen.display)
            at = s.press("j")
            times.append(s.until(lambda d: len(m := marks(d)) == 1 and m != before, at))
            s.settle(0.1)
        return start, times, memory
    finally:
        s.close()


def version(argv: list[str], pattern: str) -> str:
    out = subprocess.run(argv, capture_output=True, text=True, check=True).stdout
    found = re.search(pattern, out)
    if not found:
        sys.exit(f"bench: no version in the output of {' '.join(argv)}")
    return found[1]


def machine() -> str:
    if sys.platform == "darwin":
        chip = subprocess.run(["sysctl", "-n", "machdep.cpu.brand_string"], capture_output=True, text=True).stdout.strip()
        return f"{chip}, macOS {platform.mac_ver()[0]}"
    model = re.search(r"model name\s*:\s*(.+)", Path("/proc/cpuinfo").read_text())
    return f"{model[1] if model else platform.machine()}, Linux {platform.release()}"


def main() -> None:
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--dry-run", action="store_true", help="print the table without changing the README")
    options.add_argument("--runs", type=int, default=20, help="times to start each program (default: 20)")
    options.add_argument("--moves", type=int, default=10, help="files to move to in each run (default: 10)")
    args = options.parse_args()

    lazygit, git = shutil.which("lazygit"), shutil.which("git")
    if not lazygit or not git:
        sys.exit("bench: needs git and lazygit in PATH")
    hotfoot = ROOT / "hotfoot"
    subprocess.run(["blood", "build", "--release", "-o", hotfoot], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)

    with tempfile.TemporaryDirectory(prefix="hotfoot-bench-") as tmp:
        home = Path(tmp) / "home"
        # Only git, so that neither program finds `gh` and asks GitHub for anything.
        (home / "bin").mkdir(parents=True)
        (home / "bin" / "git").symlink_to(git)
        (home / "lazygit.yml").write_text("disableStartupPopups: true\nupdate:\n  method: never\n")
        env = {
            "HOME": str(home),
            "PATH": f"{home / 'bin'}:/usr/bin:/bin",
            "TERM": "xterm-256color",
            "COLORTERM": "truecolor",
            "LANG": "en_US.UTF-8",
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        repo = Path(tmp) / "repo"
        print("making the repository", file=sys.stderr)
        make_repo(repo, env)

        programs = {
            "hotfoot": [str(hotfoot)],
            "lazygit": [lazygit, "--use-config-file", str(home / "lazygit.yml")],
        }
        starts, moves, memory = ({name: [] for name in programs} for _ in range(3))
        for run in range(args.runs + 1):
            for name, argv in programs.items():
                start, times, rss = measure(argv, repo, env, args.moves)
                # The first run of each only fills the file cache.
                if run == 0:
                    continue
                starts[name].append(start)
                moves[name].extend(times)
                memory[name].append(rss)
            print(f"run {run} of {args.runs}", file=sys.stderr)
        git_version = subprocess.run([git, "--version"], capture_output=True, text=True, check=True).stdout.split()[2]

    def row(what: str, cells) -> str:
        return f"| {what} | {' | '.join(cells(name) for name in programs)} |"

    names = {
        "hotfoot": f"hotfoot {version([str(hotfoot), '--version'], r'hotfoot (\S+)')}",
        "lazygit": f"lazygit {version([lazygit, '--version'], r', version=([^,]+)')}",
    }
    table = "\n".join([
        row("", names.__getitem__),
        "| --- | ---: | ---: |",
        row("Start, until files and commits are shown", lambda n: f"{statistics.median(starts[n]):.0f} ms"),
        row("Move to another file, until its diff is shown", lambda n: f"{statistics.median(moves[n]):.0f} ms"),
        row("Memory after starting", lambda n: f"{statistics.median(memory[n]):.0f} MB"),
        row("Size of the program", lambda n: f"{Path(programs[n][0]).resolve().stat().st_size / 1e6:.1f} MB"),
        "",
        f"Medians of {args.runs} runs in a repository with {COMMITS:,} commits, {FILES:,} files and {CHANGED} changed "
        f"files, on {machine()}, with git {git_version}.",
    ])
    print(table)
    for name in programs:
        spread = ", ".join(
            f"{what} {min(all_[name]):.1f} to {max(all_[name]):.1f}"
            for what, all_ in (("start", starts), ("move", moves), ("memory", memory))
        )
        print(f"{name}: {spread}", file=sys.stderr)

    if args.dry_run:
        return
    text = README.read_text()
    if START not in text or END not in text:
        sys.exit(f"bench: README.md has no {START} and {END}")
    head, tail = text.split(START)[0], text.split(END)[1]
    README.write_text(f"{head}{START}\n{table}\n{END}{tail}")


if __name__ == "__main__":
    main()
