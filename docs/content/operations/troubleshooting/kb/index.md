---
description: Problems already solved, one page each, with the symptom, the cause and the fix
icon: material/lightbulb-on-outline
---

# Knowledge base

Problems already solved, one page each, so the next time takes minutes.

- [KB-001 Hermes can't find its MCP tools](001-hermes-missing-mcp-tools.md)

## Writing one

Add an entry when a problem took more than a few minutes to find and could
come back. A page is `kb/NNN-<short-name>.md`, numbered in order, and gets a
line in the list above and in the `nav` of `docs/zensical.toml`, titled by its
symptom ("HelmRelease stalled with MissingRollbackTarget"):

```markdown
---
description: <the symptom, in one line>
---

# KB-NNN <the symptom>

## Symptom

What you see: the alert, the status message, the log line. Quote the error
exactly, so search finds it.

## Cause

Why it happens.

## Fix

The commands or the change that fix it, and how to check it worked.

## Prevention

What keeps it from coming back, if anything does: a convention, an alert, a
check.
```

When the fix is a rule or a gotcha, it also goes where it applies (a README's
Gotchas, a convention), and the entry links to it.
