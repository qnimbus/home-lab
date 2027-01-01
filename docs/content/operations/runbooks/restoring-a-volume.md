---
description: Restore an app's PVC from its kopiur backup on the NAS, from the latest backup or an older one
---

# Restoring a Volume

Put an app's volume back the way it was at an earlier backup. It is for an
app on the `kopiur/backup` component, whose volume is backed up hourly to the
NAS; how that works is on [Backups → Kopiur](../../infrastructure/storage/backups.md#kopiur).

A volume that is created, by a new app or a rebuilt cluster, is filled from the
latest backup on its own. This runbook is for a volume that still exists but
holds bad data: after a failed upgrade, say.

## Steps

1. **Pick the backup.** List the app's snapshots, oldest first:

    ```bash
    just k8s kopiur snapshots <namespace>
    ```

    Note the `Snapshot` name of the one to restore (`<app>-<timestamp>`, in
    UTC). Retention keeps 24 hourly, 7 daily, 4 weekly and the last 3.

2. **Stop Flux and the app**, so nothing writes to the volume or starts the
   app again halfway:

    ```bash
    flux -n <namespace> suspend kustomization <app>
    flux -n <namespace> suspend helmrelease <app>
    ```

    If the app has a `keda` component in its `ks.yaml`, pause its
    `ScaledObject`, or KEDA starts the app again. The name is `<app>-nfs-scaler`,
    `<app>-smb-scaler`, or `<app>` for `http-scaler`:

    ```bash
    kubectl -n <namespace> annotate scaledobject <name> autoscaling.keda.sh/paused-replicas=0
    ```

    Then scale down:

    ```bash
    kubectl -n <namespace> scale deploy/<app> --replicas=0
    ```

    Use `statefulset/<app>` for a StatefulSet. Wait until the pod is gone. Then
    [check that nothing else uses the
    volume](wiping-a-volume.md#check-what-else-uses-the-volume).

3. **Restore into the volume.** Save this as `restore.yaml`, with the mover's
   UID and GID equal to `KOPIUR_MOVER_UID`/`_GID` in the app's `ks.yaml` (1000
   when they aren't set), and apply it:

    ```yaml
    apiVersion: kopiur.home-operations.com/v1alpha1
    kind: Restore
    metadata:
      name: <app>-manual
      namespace: <namespace>
    spec:
      credentialProjection:
        enabled: true
      mover:
        securityContext:
          runAsGroup: 1000
          runAsUser: 1000
      options:
        enableFileDeletion: true
      source:
        snapshotRef:
          name: <snapshot>
      target:
        pvcRef:
          name: <app>
    ```

    ```bash
    kubectl apply -f restore.yaml
    kubectl -n <namespace> get restore <app>-manual -w
    ```

    `enableFileDeletion` deletes files the backup doesn't have, so the volume
    ends up as the backup was. Without it, files created since are kept.
    Instead of `snapshotRef`, `fromPolicy: {name: <app>, asOf: <RFC 3339 time>}`
    picks the newest backup at or before that time.

4. **Start the app again** once the `Restore` is `Completed`:

    ```bash
    kubectl -n <namespace> delete restore <app>-manual
    flux -n <namespace> resume helmrelease <app>
    flux -n <namespace> resume kustomization <app>
    ```

    Flux sets the replicas back. If you paused a `ScaledObject`, remove the
    annotation:

    ```bash
    kubectl -n <namespace> annotate scaledobject <name> autoscaling.keda.sh/paused-replicas-
    ```

    Check the app, then run the [health check](health-check.md).

## Common mistakes

- **Deleting the PVC to restore it.** A volume created anew is filled from
  the _latest_ backup, which may already hold the bad data. And the app's
  Kustomization prunes and recreates only through Git.
- **Restoring while the app runs.** The volume is `ReadWriteOnce`: the mover
  can't mount it, or the app keeps writing over what it restores.
- **A mover UID other than the app's.** The files come back owned by the
  wrong user, and the app can't write them.
- **Resuming Flux before the restore has finished.** Flux scales the app back
  up, and it starts on a half-restored volume.
- **Waiting too long.** Retention removes hourly backups after a day; take
  one with `just k8s kopiur backup <namespace> <app>` before a risky change
  instead (see [Before a risky upgrade](../../infrastructure/storage/backups.md#before-a-risky-upgrade)).
