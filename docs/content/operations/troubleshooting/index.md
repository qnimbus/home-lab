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
3. **Has it happened before?** Find what you see in [Don't panic](#dont-panic)
   below, or search this site for the error message.
4. **What changed?** The last merges to `main`, Renovate's included.

For Flux itself, the `gitops-cluster-debug` agent skill traces a workload back
to the Flux object and source that deliver it.

## Don't panic

The symptom ladder: start from what you see and follow the most likely
[knowledge base](kb/index.md) entry.

### AI and agents

- A Hermes scheduled check fails with `tool discovery returned no matching
  tools` while the MCP servers run: [KB-001](kb/001-hermes-missing-mcp-tools.md)

## All entries

See the [knowledge base](kb/index.md) for every entry, and how to add one.
