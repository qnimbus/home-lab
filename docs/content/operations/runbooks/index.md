---
description: Step-by-step procedures for changing and checking the cluster and the NAS
---

# Runbooks

Step-by-step procedures. Each one is short and links to the agent skill or
page with the details.

- [Adding an app](adding-an-app.md): deploy a new application to the cluster.
- [Adding a NAS app](adding-a-nas-app.md): deploy a new Docker Compose stack
  to the NAS.
- [Health check](health-check.md): check the cluster after a change, or when
  something seems wrong.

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
