---
description: 'A HelmRelease is Stalled with MissingRollbackTarget and a reconcile doesn''t help'
---

# KB-003 :: HelmRelease stalled with `MissingRollbackTarget`

From [bykaj's KB-002](https://docs.bykaj.com/operations/troubleshooting/kb/002-helmrelease-missing-rollback-target/), adapted to this repository. Not seen in this cluster yet.

## Symptom

A HelmRelease shows `Stalled=True` with reason `MissingRollbackTarget`, and
`flux reconcile hr` changes nothing.

## Cause

The release's Helm history has no successful revision, usually because its
first install ran while something else was broken. The `cluster-apps`
defaults retry a failed install without uninstalling it, so that failed
revision stays as the only one in the history. The next upgrade fails, Flux
has nothing to roll back to, and stalls the release. A normal reconcile
skips a stalled release.

## Fix

Force an upgrade with the same values:

```sh
just k8s sync-hr <namespace> <name>
```

It sets `reconcile.fluxcd.io/forceAt` and `requestedAt` to the same value, as
`flux reconcile hr <name> --force` does. If the workload is healthy, Helm
records a `deployed` revision and the release behaves normally from then on.

## Prevention

None: it follows from whatever broke the first install.
