---
description: Problems already solved, one page each, with the symptom, the cause and the fix
icon: material/lightbulb-on-outline
---

# Knowledge base

Problems that have happened before, one entry each, laid out as symptom, cause
and fix. To find one from what you see, start at [Don't panic](../index.md#dont-panic),
the symptom ladder.

| KB                                     | Title                           |
| -------------------------------------- | ------------------------------- |
| [001](001-hermes-missing-mcp-tools.md) | Hermes can't find its MCP tools |

## Adding an entry

Add one when a problem took more than a few minutes to find and could come
back.

1. Copy an existing entry to `<next number>-<slug>.md` in this folder, and
   keep its sections: Symptom, Cause, Fix, Prevention. Title it `KB-NNN` and
   the symptom, and give it a `description:` with the symptom in one line.
2. Quote the exact error text under Symptom, so search finds it.
3. Add it to [Don't panic](../index.md#dont-panic), to the table above, and to
   the `nav` in `docs/zensical.toml`.

When the fix is a rule or a gotcha, it also goes where it applies (a page's
Gotchas, a convention), and the entry links to it.
