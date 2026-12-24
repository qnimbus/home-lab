---
description: Upgrade Talos, Kubernetes, Flux and the charts, and review a Renovate pull request before merging it
---

# Upgrades

Every upgrade starts as a pull request, nearly always one from Renovate, and
merging it is the upgrade. What differs is what to check before merging and
what to watch after. How Renovate finds versions, and which updates it merges
by itself, is on [GitOps → Renovate](../../infrastructure/architecture/gitops.md#dependencies-renovate).

## Reviewing a Renovate pull request

1. **Read the release notes** Renovate quotes, for breaking changes, renamed
   values and migrations.
2. **Read the rendered diff** konflate posts on the pull request: what
   actually changes on the cluster, not just the version.
3. **Read Claude Review's verdict.** `just github merge` shows it before each
   merge, and rebases and merges once the checks pass.
4. **A major version, or a chart that ships CRDs:** check what the chart
   drops or renames, with the
   [`helm-crds`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/helm-crds/SKILL.md)
   skill. For an app that rewrites its data on upgrade, take a backup first:
   `just k8s kopiur backup <namespace> <app>`, or `just k8s db-backup
   <namespace> <app>` for its database.
5. **After the merge**, run the [health check](health-check.md) once Flux has
   applied it. A failed upgrade rolls back by itself, unless the release
   opts out because its upgrades migrate a database, and the HelmRelease
   says why.

## Talos and Kubernetes

tuppr upgrades both from Git, one node at a time, with Ceph and the backups
as a health gate before each node. The full description is in the
[`system-upgrade` README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system-upgrade/README.md).

1. **Check that the pull request bumps both places**: the version in
   `kubernetes/talos/version.yaml` and tuppr's target (`talosupgrade.yaml` or
   `kubernetesupgrade.yaml`). Renovate bumps them together; a hand-made bump
   must too.
2. **Check that Ceph is `HEALTH_OK`.** A lingering warning, such as
   `RECENT_CRASH` after earlier reboots, holds the whole run. Archive old
   crashes with `ceph crash archive-all` in `just k8s toolbox`.
3. **Merge.** A Talos run takes one to three hours, mostly waiting for Ceph
   to recover after each node. Pushover reports each node.
4. **Watch it**, and check the versions afterwards:

    ```bash
    kubectl get talosupgrade,kubernetesupgrade -n system-upgrade -w
    just talos nodes
    ```

Talos and Kubernetes never upgrade at the same time: the second waits in
`Pending` for the first, so merging both together is safe.

## Flux

Renovate bumps Flux's version (`instance.distribution.version` in
`flux-instance`) and the `flux-operator` and `flux-instance` charts in
separate pull requests. Review them like any other. A broken Flux can't apply
its own fix, so check after the merge that every Kustomization reconciles
again: `flux get kustomizations -A --status-selector ready=false`.

## Common mistakes

- **Bumping only one side** of a Talos or Kubernetes version: the rendered
  node config and the running cluster then disagree.
- **Merging a Talos upgrade with Ceph in `HEALTH_WARN`.** The run waits
  before the first node, and `TalosUpgradePending` fires.
- **Changing a schematic through a version bump.** tuppr keeps each node's
  current schematic; a new one needs `just talos apply-node` and
  `just talos upgrade-node` (see the README).
- **Missing a node left cordoned.** A Postgres pod that hangs on shutdown
  can fail the drain and leave the node cordoned: see
  [KB-013](../troubleshooting/kb/013-talos-drain-cnpg-shutdown-hang.md).
- **Assuming no release came out.** When a core component (Cilium, Flux,
  Rook, cert-manager, a CSI driver) has had no pull request for months,
  compare its version with upstream's (see
  [Renovate](../../reference/conventions/renovate.md)).
