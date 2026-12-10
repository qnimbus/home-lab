---
description: 'renovate/artifacts fails with installing plugins is disabled in safe mode'
---

# KB-009 :: Renovate fails to update the mise lockfile

From [bykaj's KB-014](https://docs.bykaj.com/operations/troubleshooting/kb/014-renovate-mise-safe-mode/), adapted to this repository. The reason the [mise conventions](../../../reference/conventions/mise.md) ban plugins.

## Symptom

A Renovate PR that bumps a tool in `.mise/config.toml` fails its lock update
(`renovate/artifacts`) with:

```text
installing plugins is disabled in safe mode
```

## Cause

Renovate runs `mise lock` with `MISE_SAFE=1` on a fresh runner, and safe mode
won't install plugins. One tool on a plugin backend (`vfox:`, `asdf:`, or a
plugin-provided one) fails the lock for every tool in the PR. Running
`MISE_SAFE=1 mise lock` on a workstation passes when the plugin is already
installed there, so it doesn't reproduce.

## Fix

Move the tool to a backend mise ships (`aqua:`, `github:`). Renovate names
the dependency after the new key, so update any `matchDepNames` rule for it.
Test the way Renovate runs it, with the command in the
[mise conventions](../../../reference/conventions/mise.md#testing-a-change-the-way-renovate-runs-it).

## Prevention

The [mise conventions](../../../reference/conventions/mise.md#backends-no-plugins)
allow no plugins.
