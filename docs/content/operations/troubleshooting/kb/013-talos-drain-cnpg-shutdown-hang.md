---
description: 'A Talos upgrade fails to drain a node on a Postgres pod that won''t stop'
---

# KB-013 Talos upgrade fails on a Postgres pod that won't stop

From [bykaj's KB-020](https://docs.bykaj.com/operations/troubleshooting/kb/020-talos-drain-cnpg-shutdown-hang/), adapted to this repository. Not seen here yet, but nothing prevents it: see Prevention.

## Symptom

The `TalosUpgrade` `cluster` is `Failed`, and a node is
`Ready,SchedulingDisabled` on the old Talos version without having rebooted.
The upgrade job's log has:

```text
failed to drain node "<node>": error when waiting for pod "<app>-postgres-<n>" in namespace "<namespace>" to terminate: context deadline exceeded
```

Pods tied to that node stay `Pending`, its Ceph OSD and mon included.

## Cause

CloudNativePG's instance manager sometimes hangs after Postgres has stopped:
its last log line is `Releasing primary lease`. Kubernetes only kills the pod
when its grace period ends. CNPG sets that from the cluster's `stopDelay`,
1800 seconds by default, while `talosctl` gives up on a drain after 5
minutes. tuppr stops after three failed attempts and leaves the node cordoned.

## Fix

1. Uncordon the node, so its pending pods start again:
   `kubectl uncordon <node>`.
2. Wait for `HEALTH_OK` in Ceph and for every database instance to be ready.
   Don't reboot the node first: the new Talos version is already its default
   boot entry.
3. Retry the upgrade:

    ```sh
    kubectl annotate talosupgrade cluster tuppr.home-operations.com/reset="$(date)"
    ```

    If a drain hangs on a Postgres pod again, check its log that Postgres has
    stopped, then delete exactly that pod with `--grace-period=0 --force`.

## Prevention

None yet: the [postgres component](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/cluster.yaml)
keeps CNPG's defaults (`stopDelay: 1800`, `smartShutdownTimeout: 180`).
bykaj's component sets `stopDelay: 180` and `smartShutdownTimeout: 60`, so a
hung pod is killed within the drain's 5 minutes. The hang itself isn't fixed.
