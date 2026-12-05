---
name: homelab-health
description: Read-only health sweep of the home-lab cluster.
version: 1.2.0
metadata:
  hermes:
    tags: [kubernetes, flux, ceph, alertmanager, homelab]
    category: homelab
---

# Home-lab health check

A read-only sweep of the live cluster through the MCP tools: alerts and
silences, Flux, workloads, nodes, Ceph, backups, certificates and secrets,
with the noise that resolves on its own filtered out. Each run looks again
from scratch: a previous report or memory says what was wrong then, not what
is wrong now. Fixes follow the limits in your SOUL.md; this skill only finds
and explains.

## When to Use

- A scheduled check or alert watch runs it.
- The owner asks whether everything is OK, what's broken, or why something
  is down.
- An alert fires and needs triage.
- Before and after a fix, to see that nothing else regressed.

Not for: questions about one app's configuration (read its manifests in the
repo) or about the network and Home Assistant (their own tools).

## Quick reference

- The cluster tools are deferred: find one with `tool_search`, then run it
  with `tool_call`. Its `name` is one string, exactly as `tool_search`
  returned it (`mcp__litellm__kubectl_kubectl_get`); the resource kind,
  name and namespace go in its arguments, never in `name`.
- Alerts: `mcp__litellm__alertmanager_get_alerts` and
  `mcp__litellm__alertmanager_get_silences`.
- Ask narrow questions: one kind across all namespaces, filtered to what
  isn't healthy, rather than full objects. Stop digging once the cause is
  clear.
- In a scheduled run nobody can approve anything, so `execute_code` and shell
  scripts are blocked. Don't write code to filter tool output: narrow the
  call itself (namespace, label or field selector, the fields you need).
- Do what the job's prompt asks and no more: a quick watch doesn't sweep
  PVCs, certificates or backups.

## Procedure

### 1. Alerts first

- What fires now. An alert that is silenced or inhibited is known; one that
  isn't is a finding.
- The active silences and their comments. A silence's comment says why the
  condition is accepted: don't diagnose it again, but mention it if the
  silence expires within a day.
- An alert often names the broken thing already. Follow it into the steps
  below instead of running all of them blind.

### 2. Flux

- Kustomizations and HelmReleases that aren't `Ready=True`, and sources
  (GitRepository, OCIRepository) that aren't. A stuck source blocks every
  object that uses it: report the source, not each object.
- `Unknown` only while a reconcile is running. `Unknown` for more than two
  intervals is as bad as `False`.
- **Suspended is not broken.** Check `spec.suspend` before reporting an object
  that isn't Ready.
- A HelmRelease in the middle of an upgrade isn't failed yet: check its
  `status.lastAttemptedRevision` against `status.lastAppliedRevision` and the
  time of the last condition.

### 3. Workloads

- Pods not `Running` or `Succeeded`, and containers waiting in
  `CrashLoopBackOff`, `ImagePullBackOff` or `ErrImagePull`.
- Restarts: the time of the last one matters, not the count. A pod with 100
  restarts whose last was days ago, with `lastState.terminated.reason:
  Completed`, is not an incident.
- A Deployment with both `Available` and `Progressing` `True` is a normal
  rollout state, not stuck.
- PVCs that aren't `Bound`.

### 4. Nodes and Ceph

- All five nodes `Ready`, none under memory or disk pressure.
- Ceph: the `CephCluster` `rook-ceph` in namespace `rook-ceph`,
  `status.ceph.health` and `status.ceph.details`. `HEALTH_WARN` while a
  `rook-ceph-*` HelmRelease is upgrading is expected. Checks listed as muted
  are silenced on purpose.

### 5. Backups, certificates, secrets

- Kopiur `Snapshot`s (`snapshots.kopiur.home-operations.com`): a `Failed`
  phase is a finding, and so is an app whose newest `Succeeded` snapshot is
  older than its schedule allows (most run hourly).
- cert-manager `Certificate`s that aren't Ready, or expire within 14 days.
- `ExternalSecret`s and `PushSecret`s that aren't Ready.

### 6. Report

Follow the Reporting section of your SOUL.md. For each finding: namespace and
name, the status message or event as it reads, and the file in the repo that
would fix it when you know it. Mention a known or expected condition only in
a word ("Ceph WARN: rook upgrade running"). Nothing wrong: say so, and don't
make up findings to justify the run.

## Pitfalls

Warning events that fire on every run of something healthy. Report them only
when the condition named after "finding" holds.

- **`MissingDependency` on a kopiur `Snapshot`** ("waiting for VolumeSnapshot
  ... to become readyToUse"): kopiur checks the Ceph snapshot a second after
  creating it. Finding: that `Snapshot` ends `Failed`, or still waits past the
  "staging fails at" time in its message.
- **`VolumeFailedDelete` on a PV behind a kopiur `<name>-src` PVC** ("still
  attached to node", or "image ID is empty" once): the delete races the
  detach and succeeds seconds later. Finding: the PV, or the `-src` PVC, still
  exists.
- **`FailedScheduling` "waiting for ephemeral volume"** on a runner pod in
  `actions-runner-system`. Finding: the pod is still `Pending`.
- **`Errored` "set secret failed" on a PushSecret** in `network`: a 1Password
  write race, retried successfully within seconds. Finding: the PushSecret
  isn't `Ready`.

## Verification

A source you couldn't read is unknown, not healthy.

- Before saying "All healthy", or answering `[SILENT]` in a watch, check that
  every source the run needed returned data: Alertmanager, and Flux for a
  watch; every step above for a full check.
- In a scheduled run, when one of them failed (a tool error, a timeout, a
  refused call), start the reply with `[CRON_FAILURE]` on its own line, then
  say which source failed and the error, followed by whatever you did check.
  Never `[SILENT]` in that case.
