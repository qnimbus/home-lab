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

### Flux and GitOps

- A Kustomization fails with `must be of type object: "null"`, but a kubectl
  dry run passes: [KB-002](kb/002-flux-empty-object-null.md)
- A HelmRelease is `Stalled` with `MissingRollbackTarget` and a reconcile
  doesn't help: [KB-003](kb/003-helmrelease-missing-rollback-target.md)
- A chart bump removed a field from a release bootstrap installs, but it's
  still on the live object: [KB-004](kb/004-bootstrap-helm-field-manager-leftovers.md)
- An `OCIRepository` on `charts-mirror` fails with `DENIED: requested access
  to the resource is denied`: [KB-012](kb/012-charts-mirror-chart-pruned.md)

### Networking and certificates

- Requests allowed by a `toFQDNs` egress rule hang until they time out:
  [KB-005](kb/005-tofqdns-timeouts.md)
- A `Certificate` stays not ready after the cause was fixed, or fails with
  `404 No order for ID`: [KB-007](kb/007-certificate-retry-backoff.md)
- Each Tailscale operator restart adds a `tailscale-operator-N` device to the
  tailnet: [KB-014](kb/014-tailscale-operator-new-device-per-restart.md)
- `CephNodeNetworkPacketDrops` fires, or `node_network_receive_drop_total`
  climbs on a node's NIC: [KB-015](kb/015-nic-receive-drops.md)

### Storage, backups and upgrades

- Kopiur backups fail with `PermissionDenied` on `/var/cache/kopia`:
  [KB-006](kb/006-kopiur-mover-uid-change.md)
- A Talos upgrade fails with `failed to drain node` on a Postgres pod, and the
  node stays cordoned: [KB-013](kb/013-talos-drain-cnpg-shutdown-hang.md)
- An app on Dragonfly logs `script tried accessing undeclared key`:
  [KB-016](kb/016-dragonfly-undeclared-keys.md)

### Monitoring

- nut-exporter crash loops with `Access denied`:
  [KB-008](kb/008-nut-exporter-access-denied.md)

### AI and agents

- A Hermes scheduled check fails with `tool discovery returned no matching
  tools` while the MCP servers run: [KB-001](kb/001-hermes-missing-mcp-tools.md)
- Every Hermes call to one MCP server fails with `MCPError: Session not found`:
  [KB-017](kb/017-litellm-stale-mcp-session.md)

### Renovate and local tooling

- A mise tool bump fails `renovate/artifacts` with `installing plugins is
  disabled in safe mode`: [KB-009](kb/009-renovate-mise-safe-mode.md)
- An image with a release-age rule never gets update PRs:
  [KB-010](kb/010-renovate-release-age-holds-forever.md)
- yamllint fails on a trailing space after `-` that keeps coming back:
  [KB-011](kb/011-oxfmt-dash-comment-trailing-space.md)

## All entries

See the [knowledge base](kb/index.md) for every entry, and how to add one.
