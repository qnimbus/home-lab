---
description: Running the cluster and the NAS day to day, and what to do when something breaks
icon: material/wrench
---

# Operations

Running the cluster and the NAS day to day, and what to do when something
breaks. The pages under [Infrastructure](../infrastructure/index.md) and
[Platforms](../platforms/index.md) describe how things are built; these
describe what to do with them.

- [Runbooks](runbooks/index.md): step-by-step procedures, such as adding an
  app or checking the cluster's health after a change.
- [Alerting](alerting/index.md): where alerts come from, where they go, and how to
  silence one.
- [Troubleshooting](troubleshooting/index.md): known noise, and a knowledge
  base of problems already solved.
- [History](history/index.md): incidents and major migrations, and what
  changed because of them.

Most runbooks have an agent skill in
[`.agents/skills/`](https://github.com/qnimbus/home-lab/tree/main/.agents/skills)
with the full procedure. The skill is the canonical version, and the runbook
is the short one a person reads: when the two disagree, the skill wins and the
runbook is fixed.
