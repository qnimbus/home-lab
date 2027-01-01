---
description: Empty or reformat an app's PVC that kopiur backs up, without the old data being restored into it
---

# Wiping a Volume

Make an app start over with an empty volume. It is for an app on the
[`kopiur/backup` component](../../infrastructure/storage/backups.md#kopiur).

**Deleting the PVC doesn't wipe it:** a new claim is filled from the latest
backup.

Before you start:

- **The backups keep the old data** until retention removes them, about four
  weeks, and the pinned one from step 2 until you delete it.
- **Only the volume is emptied.** An app's Postgres database has its own
  reset: [Starting over with an empty database](../../infrastructure/storage/postgres.md#starting-over-with-an-empty-database).

`<claim>` below is the app's name, unless its `ks.yaml` sets `KOPIUR_CLAIM`.

## Steps

1. **Stop Flux and the app**:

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

    Then scale down (`statefulset/<app>` for a StatefulSet):

    ```bash
    kubectl -n <namespace> scale deploy/<app> --replicas=0
    ```

    Wait until the pod is gone. Then [check that nothing else uses the
    volume](#check-what-else-uses-the-volume).

2. **Take a backup** to undo the wipe with, now that nothing writes to the
   volume. Retention keeps it. The command waits until it has finished; go on
   only if it reports that the snapshot succeeded:

    ```bash
    just k8s kopiur backup <namespace> <claim>
    ```

3. **Wipe the volume.** Delete its files, which is enough to start the app
   over:

    ```bash
    just k8s browse-pvc <namespace> <claim>
    ```

    ```sh
    find /mnt -mindepth 1 -delete
    ls -A /mnt    # prints nothing
    exit
    ```

    For a new filesystem, when the old one is damaged, [replace the
    claim](#reformatting) instead.

4. **Start the app again**:

    ```bash
    flux -n <namespace> resume helmrelease <app>
    flux -n <namespace> resume kustomization <app>
    ```

    If you paused a `ScaledObject`, remove the annotation:

    ```bash
    kubectl -n <namespace> annotate scaledobject <name> autoscaling.keda.sh/paused-replicas-
    ```

    Check that the app comes up as a new install, then run the
    [health check](health-check.md).

To undo the wipe, follow [Restoring a volume](restoring-a-volume.md) with the
backup from step 2. Once you no longer need it, delete its `Snapshot` with the
command step 2 printed, which deletes the backup too.

## Check what else uses the volume

A Job that is already running, or a workload from another Kustomization, can
still write to the claim. List the pods and CronJobs that mount it:

```bash
kubectl -n <namespace> get pods,cronjobs -o json | jq -r --arg claim <claim> '
  .items[]
  | select(.status.phase != "Succeeded" and .status.phase != "Failed")
  | select([.. | .claimName? // empty] | index($claim))
  | "\(.kind) \(.metadata.name)"
    + " owner=\(.metadata.ownerReferences[0].kind // "none")"
    + " release=\(.metadata.labels["app.kubernetes.io/instance"] // "none")"
    + (if .spec.suspend then " suspended" else "" end)'
```

Go on only when it prints nothing, or only CronJobs marked `suspended`.

- **A pod with `owner=Job`:** wait for the Job to finish.
- **A CronJob that isn't `suspended`, or any other pod:** stop its
  Kustomization. To find its name, put the `release` value in this command and
  read the last column:

    ```bash
    kubectl -n <namespace> get helmrelease <release> -L kustomize.toolkit.fluxcd.io/name
    ```

    Then run `just k8s stop <namespace> <kustomization>`. After the last step of
    your runbook, run `just k8s start` with the same arguments.

For Plex, the other user is the cleanup CronJob of `plex-tools`:
`just k8s stop media plex-tools`.

## Reformatting

This replaces step 3. It deletes the claim and creates it again by hand,
without the `dataSourceRef` that makes kopiur fill it. It works for a
`ceph-block` claim, the component's default.

1. Save the claim's definition. It keeps the labels, which Flux needs to
   manage the claim, and the current size:

    ```bash
    kubectl -n <namespace> get pvc <claim> -o json |
      jq '{apiVersion, kind,
           metadata: (.metadata | {name, namespace, labels}),
           spec: (.spec | {accessModes, resources, storageClassName, volumeMode})}' \
      > claim.json
    ```

2. Check that `claim.json` is complete, then delete the claim and create it
   again:

    ```bash
    kubectl -n <namespace> delete pvc <claim>
    kubectl create -f claim.json
    kubectl -n <namespace> get pvc <claim>    # Bound
    ```

Continue with step 4. Flux leaves the new claim as it is, because of its
`kustomize.toolkit.fluxcd.io/ssa: IfNotPresent` label. A later rebuild of the
cluster creates the claim from Git again, filled from the latest backup.

## Common mistakes

- **Deleting the PVC and letting Flux recreate it.** kopiur restores the
  latest backup into it.
- **Resuming Flux before the new claim exists** when reformatting. Flux
  creates it from Git, with the restore.
- **Deleting the snapshots to get an empty volume.** That removes every way
  back.
