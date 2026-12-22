#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Regenerate docs/includes/abbreviations.md from the Glossary page.

Every page gets that file appended (pymdownx.snippets `auto_append`), so the
abbr extension turns each term in the prose into an <abbr> whose tooltip is
the first sentence of its definition. Each term also gets its plural, with the
same tooltip: `<term>s`, or `<term>es` when it ends in "s" (UPS, UPSes). assets/javascripts/glossary.js
then links the first one on each page to its entry, at /reference/glossary/#<id>.

An entry is a definition-list term with its anchor, `CNPG { #cnpg }`, followed
by `:   definition`. The anchor must be the term's slug (lowercase, runs of
other characters as `-`), because the script links by slugging the term.

Usage: glossary.py [--check]
  --check  exit non-zero if the file is out of date or an entry's anchor is wrong
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGE = ROOT / "docs" / "content" / "reference" / "glossary.md"
OUT = ROOT / "docs" / "includes" / "abbreviations.md"
HEADER = (
    "<!-- Generated from docs/content/reference/glossary.md by `just docs glossary`: don't edit. -->\n\n"
)

TERM = re.compile(r"^(?P<term>[^\s:#<!-][^{]*?)\s*\{\s*#(?P<id>[\w-]+)\s*\}\s*$")


def slug(term: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", term.lower()).strip("-")


def plain(markdown: str) -> str:
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", markdown)  # [text](url) -> text
    text = text.replace("`", "").replace("*", "")
    return " ".join(text.split())


def first_sentence(text: str) -> str:
    match = re.search(r"^.*?[.!?](?=\s|$)", text)
    return match.group(0) if match else text


def parse(lines: list[str]) -> tuple[list[tuple[str, str]], list[str]]:
    entries, errors = [], []
    i = 0
    while i < len(lines):
        line = lines[i]
        nxt = lines[i + 1] if i + 1 < len(lines) else ""
        if line.strip() and not line.startswith(" ") and nxt.startswith(":   "):
            match = TERM.match(line)
            if not match:
                errors.append(f"glossary term without an anchor: {line.strip()!r}")
                i += 1
                continue
            term, anchor = match["term"], match["id"]
            if anchor != slug(term):
                errors.append(f"{term!r}: anchor #{anchor} must be #{slug(term)}")
            body = [nxt[4:]]
            i += 2
            while i < len(lines) and lines[i].startswith("    "):
                body.append(lines[i].strip())
                i += 1
            entries.append((term, first_sentence(plain(" ".join(body)))))
            continue
        i += 1
    return entries, errors


def main() -> None:
    check = "--check" in sys.argv[1:]
    entries, errors = parse(PAGE.read_text().splitlines())
    if errors:
        sys.exit("error: " + "\n       ".join(errors))
    forms = []
    for term, tip in entries:
        forms.append((term, tip))
        forms.append((f"{term}es" if term.lower().endswith("s") else f"{term}s", tip))
    body = HEADER + "".join(f"*[{form}]: {tip}\n" for form, tip in forms)
    current = OUT.read_text() if OUT.exists() else ""
    if check:
        if current != body:
            sys.exit(f"error: {OUT.relative_to(ROOT)} is out of date: run `just docs glossary`")
        return
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text(body)


if __name__ == "__main__":
    main()
