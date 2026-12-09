---
description: Incidents and major migrations, and what changed because of them
icon: material/history
---

# History

Incidents and major migrations, written up once they are over. This is the
only place in the repository for history: the READMEs and the other pages on
this site describe the current state, and leave the past to Git.

### Incidents

| Date | Incident | Impact |
| --- | --- | --- |
| 2026-12 | [kguardian supply-chain scanning](2026-12-kguardian-supply-chain.md) | image vulnerability scanning turned off again after kguardian\'s broker kept running out of memory. |
| 2026-10 | [etcd fragmentation](2026-10-etcd-fragmentation.md) | Recurring alert, no outage |

### Migrations

| Date | Migration |
| --- | --- |
| 2026-12 | [Cilium service topology for Spegel](2026-12-cilium-service-topology.md) |

## Writing one

A page is `history/YYYY-MM-<short-name>.md`, and gets a line in the list above
and in the `nav` of `docs/zensical.toml`, under Incidents or Migrations.

- **An incident:** what broke and how it was noticed, a timeline in UTC, the
  cause, the fix, and what changed so it doesn't happen again.
- **A migration:** what moved from what to what, and why; the steps as they
  were run; what went wrong; what is left over.

Link the pull requests or commit. A write-up isn't updated when things change later: the
current state is on the other pages.
