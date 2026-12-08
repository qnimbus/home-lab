---
description: Warnings and alerts that fire routinely and are not a problem, and how to tell when they are
---

# Known noise

What fires routinely and resolves on its own, and when it stops being noise.
The [health check](../runbooks/health-check.md)'s `warning-events.sh` drops
these events once they have resolved.

## Events

| Event                                              | From                                         | A problem when                                                     |
| -------------------------------------------------- | -------------------------------------------- | ------------------------------------------------------------------ |
| `MissingDependency` on a kopiur `Snapshot`         | every backup run, checked a second too early | the `Snapshot` is `Failed`, or still waiting past its deadline     |
| `VolumeFailedDelete` on a `-src` PV                | every backup run, while the volume detaches  | the PV, or its `-src` PVC, is still there                          |
| `FailedScheduling` "waiting for ephemeral volume"  | GitHub runner pods                           | the pod stays `Pending`                                            |
| `Errored` "set secret failed" on a PushSecret      | the certificate PushSecrets in `network`     | the PushSecret isn't `Ready`                                       |

## States

- **`Available` and `Progressing` both `True`** on a Deployment: a normal
  rollout.
- **A suspended Kustomization or HelmRelease** that isn't Ready: suspended on
  purpose.
- **Ceph `HEALTH_WARN` during a Rook upgrade**, and `(muted: ...)` checks.
- **A high restart count with no recent restart.**

## Silenced alerts

Each `Silence` in
[`silence-operator/silences/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/silence-operator/silences)
is a condition accepted for good:

| Alert                       | Matches | Why                                                                          |
| --------------------------- | ------- | ---------------------------------------------------------------------------- |
| `NodeMemoryHighUtilization` | the NAS | ZFS fills free memory with its cache, which Linux doesn't count as available |
