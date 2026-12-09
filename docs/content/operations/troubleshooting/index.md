---
description: What to rule out first when something breaks, and the problems already solved
icon: material/stethoscope
---

# Troubleshooting

When something breaks, work down this list before digging in:

1. **Is it known?** Check [Known noise](known-noise.md) and the active
   silences.
2. **What does the [health check](../runbooks/health-check.md) show?** A
   failing Kustomization or HelmRelease usually names the cause in its
   message.
3. **Has it happened before?** Look in the [knowledge base](kb/index.md), or
   search this site for the error message.
4. **What changed?** The last merges to `main`, Renovate's included.

For Flux itself, the `gitops-cluster-debug` agent skill traces a workload back
to the Flux object and source that deliver it.
