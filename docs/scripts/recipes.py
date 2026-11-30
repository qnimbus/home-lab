#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Regenerate the recipe tables in docs/content/reference/just-recipes.md.

Everything in them comes from `just --dump`: each module's doc is the comment
above its `mod` line, each recipe's the `[doc]` attribute. Private recipes are
left out. Only the region between the `recipes:start` and `recipes:end`
markers is rewritten.

Usage: recipes.py [--check]
  --check  exit non-zero if the page is out of date
Either way, a public recipe or a module without a doc fails the run.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGE = ROOT / "docs" / "content" / "reference" / "just-recipes.md"
REPO_BLOB = "https://github.com/qnimbus/home-lab/blob/main"
START, END = "<!-- recipes:start -->", "<!-- recipes:end -->"
CODE_SPAN = re.compile(r"(`[^`]*`)")


def dump() -> dict:
    out = subprocess.run(
        ["just", "--justfile", str(ROOT / ".justfile"), "--dump", "--dump-format", "json"],
        capture_output=True,
        check=True,
        cwd=ROOT,
        text=True,
    )
    return json.loads(out.stdout)


def markdown(text: str) -> str:
    """Escape a doc string for a table cell, leaving its code spans alone."""
    parts = CODE_SPAN.split(text)
    for i in range(0, len(parts), 2):
        parts[i] = parts[i].replace("<", "&lt;").replace(">", "&gt;").replace("|", "\\|")
    return "".join(parts)


def sentence(doc: str | None) -> str:
    """A doc string as a sentence: docs leave the full stop off, as `just --list` shows them."""
    doc = markdown(doc or "")
    return doc if not doc or doc.endswith((".", "!", "?")) else doc + "."


def parameter(p: dict) -> str:
    if p["long"]:
        flag = f"--{p['long']}"
        return f"[{flag}]" if p["value"] is not None else f"[{flag}=<{p['name']}>]"
    # A pattern that is a plain list of choices reads better than the name.
    pattern = "|".join(p["pattern"]) if isinstance(p["pattern"], list) else p["pattern"]
    name = pattern if pattern and re.fullmatch(r"[\w|-]+", pattern) else p["name"]
    if p["kind"] == "star":
        return f"[{name}...]"
    if p["kind"] == "plus":
        return f"<{name}>..."
    if p["default"] is not None:
        return f"[{name}]"
    return f"<{name}>"


def confirms(recipe: dict) -> bool:
    return any(a == "confirm" or (isinstance(a, dict) and "confirm" in a) for a in recipe["attributes"])


def render(module: dict, path: list[str], errors: list[str], out: list[str]) -> None:
    command = " ".join(["just", *path])
    recipes = [r for r in module["recipes"].values() if not r["private"]]
    if path:
        source = Path(module["source"]).resolve().relative_to(ROOT)
        if not module["doc"]:
            errors.append(f"module `{command}` has no doc: add a comment above its `mod` line")
        out += [
            f"{'#' * (len(path) + 1)} `{command}`",
            "",
            f"{sentence(module['doc'])} Source: [`{source}`]({REPO_BLOB}/{source}).",
            "",
        ]
    if recipes:
        out += ["| Recipe | Does |", "| --- | --- |"]
        for r in sorted(recipes, key=lambda r: r["name"]):
            usage = " ".join([command, r["name"], *(parameter(p) for p in r["parameters"])])
            if not r["doc"]:
                errors.append(f"recipe `{command} {r['name']}` has no [doc]")
            doc = sentence(r["doc"])
            if confirms(r):
                doc += " *Asks first.*"
            out.append(f"| `{usage}` | {doc} |")
        out.append("")
    for name in sorted(module["modules"]):
        render(module["modules"][name], [*path, name], errors, out)


def main() -> None:
    check = "--check" in sys.argv[1:]
    errors: list[str] = []
    lines: list[str] = []
    render(dump(), [], errors, lines)
    if errors:
        sys.exit("error: " + "\n       ".join(errors))

    page = PAGE.read_text()
    head, sep, rest = page.partition(START)
    _, sep2, tail = rest.partition(END)
    if not sep or not sep2:
        sys.exit(f"error: {PAGE.relative_to(ROOT)} lacks the {START} / {END} markers")
    new = f"{head}{START}\n\n" + "\n".join(lines) + f"\n{END}{tail}"
    if new == page:
        return
    if check:
        sys.exit(f"error: {PAGE.relative_to(ROOT)} is out of date: run `just docs recipes`")
    PAGE.write_text(new)


if __name__ == "__main__":
    main()
