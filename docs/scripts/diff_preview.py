#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Serve the docs site with changed blocks highlighted (`just docs serve --diff`).

Copies the site to a temporary directory and, in every page that differs from
the base commit, shows removed blocks in red and added ones in green. The
working tree is only read. Edits are picked up while it runs.

The comparison is with the merge base of --base and HEAD, so commits that are
only on the base don't show. Blocks are compared, not words: a changed list or
table is highlighted whole. Only Markdown is compared; a deleted page and a
change to the navigation, CSS or JavaScript aren't highlighted.

Usage: diff_preview.py [--base REF] [--addr HOST:PORT]
"""

import argparse
import difflib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "docs"
# What Zensical reads, relative to docs/
SOURCES = ("content", "includes", "zensical.toml")
CSS = "content/assets/css/branding.css"

STYLE = """
/* Added by scripts/diff_preview.py */
.md-typeset .diff-old, .md-typeset .diff-new {
  display: flow-root;
  margin: 1em 0;
  padding: 0 0.8rem;
  border-left: 0.25rem solid;
}
.md-typeset .diff-old { border-color: #e5484d; background: #e5484d1f; }
.md-typeset .diff-new { border-color: #30a46c; background: #30a46c1f; }
.md-typeset .diff-old::before, .md-typeset .diff-new::before {
  display: block;
  margin-top: 0.6em;
  font-size: 0.6rem;
  font-weight: 700;
  text-transform: uppercase;
}
.md-typeset .diff-old::before { content: "Before"; color: #e5484d; }
.md-typeset .diff-new::before { content: "After"; color: #30a46c; }
"""

FENCE = re.compile(r"^\s*(`{3,}|~{3,})")
LIST_ITEM = re.compile(r"^([-*+]|\d+\.)\s")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)(\s*\{[^}]*\})?\s*$")


def git(*args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(ROOT), *args], check=True, capture_output=True, text=True
    ).stdout


def split(text: str) -> tuple[str, list[str]]:
    """The front matter, and the page as blocks that can each be wrapped."""
    front = ""
    if text.startswith("---\n") and (end := text.find("\n---\n", 3)) != -1:
        front, text = text[: end + 5], text[end + 5 :]

    chunks: list[list[str]] = []
    chunk: list[str] = []
    fence = ""
    for line in text.splitlines():
        if match := FENCE.match(line):
            if not fence:
                fence = match[1]
            elif match[1].startswith(fence) and line.strip() == match[1]:
                fence = ""
        if not line.strip() and not fence:
            if chunk:
                chunks.append(chunk)
                chunk = []
            continue
        chunk.append(line)
    if chunk:
        chunks.append(chunk)

    # Indented continuations, loose lists and tab sets belong to the block above
    blocks: list[str] = []
    for chunk in chunks:
        first = chunk[0]
        previous = blocks[-1] if blocks else ""
        joins = previous and (
            first.startswith((" ", "\t", ":   "))
            or (LIST_ITEM.match(first) and LIST_ITEM.match(previous))
            or (first.startswith("===") and previous.startswith("==="))
        )
        if joins:
            blocks[-1] += "\n\n" + "\n".join(chunk)
        else:
            blocks.append("\n".join(chunk))
    return front, blocks


def wrap(blocks: list[str], kind: str) -> list[str]:
    """The blocks under one highlight, or nothing when there are none."""
    out, group = [], []

    def close() -> None:
        if group:
            body = "\n\n".join(group)
            out.append(f'<div class="diff-{kind}" markdown>\n\n{body}\n\n</div>')
            group.clear()

    for block in blocks:
        heading = HEADING.match(block)
        if heading and kind == "old":
            block = f"**{heading[2]}**"  # no second anchor or contents entry
        elif heading and len(heading[1]) == 1:
            close()
            out.append(block)  # the page takes its title from here
            continue
        group.append(block)
    close()
    return out


def highlight(before: str, after: str) -> str:
    front, new = split(after)
    _, old = split(before)
    out: list[str] = []
    matcher = difflib.SequenceMatcher(a=old, b=new, autojunk=False)
    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "equal":
            out += new[j1:j2]
            continue
        out += wrap(old[i1:i2], "old") + wrap(new[j1:j2], "new")
    return front + "\n" + "\n\n".join(out) + "\n"


def changed_pages(base: str) -> dict[str, str]:
    """Pages that differ from the base, relative to docs/, with their old text."""
    names = git("diff", "--name-only", "--no-renames", base, "--", "docs/content")
    names += git("ls-files", "--others", "--exclude-standard", "--", "docs/content")
    pages = {}
    for name in names.splitlines():
        if not name.endswith(".md") or not (ROOT / name).exists():
            continue
        try:
            before = git("show", f"{base}:{name}")
        except subprocess.CalledProcessError:
            before = ""  # a new page
        pages[name.removeprefix("docs/")] = before
    return pages


def files() -> dict[str, Path]:
    found = {}
    for source in SOURCES:
        path = DOCS / source
        for file in [path] if path.is_file() else path.rglob("*"):
            if file.is_file():
                found[file.relative_to(DOCS).as_posix()] = file
    return found


def sync(work: Path, base: str) -> list[str]:
    """Bring the copy up to date, writing only what changed, so reloads stay small."""
    pages = changed_pages(base)
    wanted = files()
    for name, file in wanted.items():
        data = file.read_bytes()
        if name in pages:
            data = highlight(pages[name], data.decode()).encode()
        elif name == CSS:
            data += STYLE.encode()
        target = work / name
        if not target.exists() or target.read_bytes() != data:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
    for source in SOURCES[:2]:
        for target in (work / source).rglob("*"):
            if target.is_file() and target.relative_to(work).as_posix() not in wanted:
                target.unlink()
    return sorted(pages)


def url(addr: str, page: str) -> str:
    path = page.removeprefix("content/").removesuffix(".md")
    path = path.removesuffix("index").rstrip("/")
    return f"http://{addr}/{path}/" if path else f"http://{addr}/"


def stamp() -> list[tuple[str, int]]:
    return sorted((name, file.stat().st_mtime_ns) for name, file in files().items())


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default="origin/main")
    parser.add_argument("--addr", default="localhost:8000")
    args = parser.parse_args()

    try:
        base = git("merge-base", args.base, "HEAD").strip()
    except subprocess.CalledProcessError as error:
        sys.exit(f"error: no merge base with {args.base!r}: {error.stderr.strip()}")

    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    with tempfile.TemporaryDirectory(prefix="docs-diff-") as directory:
        work = Path(directory)
        seen = stamp()
        pages = sync(work, base)
        print(f"Changes since {args.base}:")
        for page in pages:
            print(f"  {url(args.addr, page)}")
        if not pages:
            print("  no page differs yet")
        sys.stdout.flush()

        server = subprocess.Popen(
            ["zensical", "serve", "-f", "zensical.toml", "-a", args.addr], cwd=work
        )
        try:
            while server.poll() is None:
                time.sleep(1)
                if (now := stamp()) != seen:
                    seen = now
                    sync(work, base)
        except KeyboardInterrupt:
            pass
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
