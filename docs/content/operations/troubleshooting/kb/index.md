---
description: Problems already solved, one page each, with the symptom, the cause and the fix
icon: material/lightbulb-on-outline
---

# Knowledge Base

Problems that have happened before, one entry each, laid out as symptom, cause
and fix. To find one from what you see, start at [Don't panic](../index.md#dont-panic),
the symptom ladder. An entry adapted from another cluster's knowledge base says
so at the top, and whether it has been seen here.

| KB                                                      | Title                                                        |
| ------------------------------------------------------- | ------------------------------------------------------------ |
| [001](001-hermes-missing-mcp-tools.md)                  | Hermes can't find its MCP tools                              |
| [002](002-flux-empty-object-null.md)                    | Flux applies `{}` as `null`                                  |
| [003](003-helmrelease-missing-rollback-target.md)       | HelmRelease stalled with `MissingRollbackTarget`             |
| [004](004-bootstrap-helm-field-manager-leftovers.md)    | Leftover fields on bootstrap-installed releases              |
| [005](005-tofqdns-timeouts.md)                          | `toFQDNs` egress rule times out                              |
| [006](006-kopiur-mover-uid-change.md)                   | Kopiur backups fail after a mover UID change                 |
| [007](007-certificate-retry-backoff.md)                 | Certificate stuck after a failed issuance                    |
| [008](008-nut-exporter-access-denied.md)                | nut-exporter crash loops with `ACCESS-DENIED`                |
| [009](009-renovate-mise-safe-mode.md)                   | Renovate fails to update the mise lockfile                   |
| [010](010-renovate-release-age-holds-forever.md)        | Renovate never updates an image with a release-age rule      |
| [011](011-oxfmt-dash-comment-trailing-space.md)         | yamllint fails on a trailing space after `-`                 |
| [012](012-charts-mirror-chart-pruned.md)                | Chart pull `DENIED` from the charts mirror                   |
| [013](013-talos-drain-cnpg-shutdown-hang.md)            | Talos upgrade fails on a Postgres pod that won't stop        |
| [014](014-tailscale-operator-new-device-per-restart.md) | Tailscale operator joins as a new device after every restart |
| [015](015-nic-receive-drops.md)                         | Packet drops on a node's NIC                                 |
| [016](016-dragonfly-undeclared-keys.md)                 | Dragonfly refuses a script with `undeclared key`             |
| [017](017-litellm-stale-mcp-session.md)                  | Hermes gets `Session not found` from an MCP server           |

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
