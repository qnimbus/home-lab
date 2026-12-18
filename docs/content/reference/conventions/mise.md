---
paths:
  - ".mise/**"
  - ".renovaterc.json5"
  - ".github/workflows/renovate.yaml"
description: Which backends a mise tool may use, and why the lockfile stays at format 1
---

# mise tool conventions

For `.mise/config.toml` and `.mise/mise.lock`.

## Backends: no plugins

A tool goes on a backend mise ships: a registry short name (`kubectl`), or
`aqua:`, `github:`, `pypi:` or `npm:`. Never a plugin: no `[plugins]`
section, no `vfox:`/`asdf:` tool, no plugin-provided backend such as
`krew:`. A kubectl plugin with GitHub releases goes on `github:`, as
`github:elsesiy/kubectl-view-secret` does.

Why: Renovate regenerates the lockfile with `MISE_SAFE=1` on a fresh
runner, and safe mode refuses to install plugins. One plugin fails the lock
for every tool, so each mise PR then carries a stale lockfile.

## Lockfile format 1

`.mise/mise.lock` stays at `lockfile_version = 1`: each tool's version,
checksums and download URLs, nothing more. Renovate's own `mise lock` keeps
it up to date, with no post-upgrade task.

From format 2 on, mise also locks the dependencies of every `pypi:` and
`npm:` tool, in a directory per tool under `.mise/locks/`, and building a
pypi tool's lock needs uv. Renovate's own `mise lock` runs without uv, so
every mise PR failed its `renovate/artifacts` status, which stops
`just github merge`. Working around that took a post-upgrade task with uv,
python and mise of whatever version containerbase picked, and each piece
could fail the PR the same way.

- **The cost:** the dependencies of `yamllint`, `pypi:ansible`,
  `pypi:ansible-core`, `pypi:zensical` and `oxfmt` are resolved when they
  are installed, not pinned. A new release of one can change what validate
  or the docs build installs without a PR. The Python cap in
  `.renovaterc.json5` (`<3.15`) stays for that reason.
- **Never run `mise lock --upgrade`.** It moves the file to the newest
  format and brings `.mise/locks/` and the failures back. Every mise
  command warns that the file is on format 1; that warning is expected.
- **`pypi:` and `pipx:` are the same backend.** Renaming a tool doesn't
  change how it is locked; it only gives it a new install directory and
  lock entry.

## Renovate waits a day for every mise tool

mise holds back any release younger than its default `minimum_release_age`
(24h, every backend) unless the pin is an exact version, and a `v`-prefixed
pin (`v0.8.2`) isn't. Renovate's `mise lock` then refuses the version, and
one young tool fails the lock of the whole `mise tools` group. Safe mode
ignores `[settings]` in `.mise/config.toml`, so the wait is a
`minimumReleaseAge: "1 day"` rule in `.renovaterc.json5` instead. Don't
shorten it, and don't exempt a tool other than `talos` (an exact pin, kept
in step with the rest of the Talos group).

A PR whose lock failed this way doesn't retry by itself: once the release
is a day old, tick its rebase/retry checkbox.

## Testing a change the way Renovate runs it

Run on a copy of `.mise/` outside the repo: a worktree under
`.claude/worktrees/` also loads the main checkout's `.mise/config.toml`.
Point the global config at an empty file, so plugins installed on the
workstation don't mask or cause a failure:

```sh
d=$(mktemp -d) && git archive HEAD .mise | tar x -C "$d" && cd "$d" && touch empty.toml &&
  MISE_SAFE=1 MISE_DATA_DIR="$d/data" MISE_CACHE_DIR="$d/cache" MISE_CONFIG_DIR="$d/cfg" \
  MISE_GLOBAL_CONFIG_FILE="$d/empty.toml" MISE_SYSTEM_CONFIG_FILE="$d/empty.toml" \
  MISE_TRUSTED_CONFIG_PATHS="$d" mise lock
```
