---
description: Repeatable operational procedures
icon: material/book-open-variant
---

# Runbooks

Step-by-step procedures for recurring and disaster-recovery operations.
Each one is short and links to the agent skill or page with the details.

- [Bootstrap](bootstrap.md): set up a workstation, bring the cluster or the
  NAS up from nothing, and renew the cluster's admin credentials.
- [Upgrades](upgrades.md): Talos, Kubernetes, Flux and the charts, and
  reviewing a Renovate pull request.
- [Health check](health-check.md): check the cluster after a change, or when
  something seems wrong.
- [New database](new-database.md): give an app its own Postgres or Dragonfly.
 
- [Adding an app](adding-an-app.md): deploy a new application to the cluster.
- [Adding a NAS app](adding-a-nas-app.md): deploy a new Docker Compose stack
  to the NAS.
- [Retiring an app](retiring-an-app.md): remove an app without losing data by
  accident.
- [Restoring a volume](restoring-a-volume.md): restore a PVC from its kopiur
  backup.
- [Wiping a volume](wiping-a-volume.md): empty or reformat a PVC that kopiur
  backs up.
- [Restoring after losing the NAS](losing-the-nas.md): what to rebuild first,
  and how to restore a database from the copies in Backblaze B2.
- [Domains](domains.md): add, rename or remove a hostname or DNS record.

!!! tip "Prerequisites for every runbook"

    - `mise install` has been run, so every tool is on the pinned version.
    - `op` is signed in.
    - `talosconfig` and `kubeconfig` are at the repo root. mise sets
      `TALOSCONFIG` and `KUBECONFIG` to point at them. On a new machine,
      `just bootstrap restore-configs` restores both from 1Password.

## Writing one

- **One task per page**, named for what it does: "Adding an app", not "Apps".
- **Steps first.** A numbered list of what to do, with the commands in code
  blocks, then the common mistakes.
- **Link, don't copy.** Templates and rules live in the skill or the
  [conventions](../../reference/conventions/index.md); the runbook says which
  step needs them.
- **A runbook with a skill** is named in that skill's opening lines, which
  ask whoever changes the skill to change the runbook in the same commit.
- **A new page** goes in the list above and in the `nav` of
  `docs/zensical.toml`.
