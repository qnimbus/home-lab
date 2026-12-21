---
description: Where app data lives, Ceph, node-local volumes and the NAS, and how it is backed up
icon: material/database
---

# Storage

| Tier | StorageClass | Backed by | Replicated | Backed up | For |
| --- | --- | --- | --- | --- | --- |
| Block | `ceph-block` (default) | [Rook-Ceph](ceph.md), one 2 TB NVMe per node | Yes, across nodes | With [kopiur](backups.md#kopiur), when the app uses it | App volumes, through `components/kopiur/backup` |
| Local | `openebs-hostpath` | A directory on the node's system disk | No | No | Databases that replicate themselves, caches, throwaway data |
| NAS, dynamic | `nfs` | A subdirectory per PVC on the NAS | ZFS on the NAS | No | Small, rebuildable app state, through `components/nfs` |
| NAS, static | `smb` (no StorageClass), or a raw `type: nfs` mount | A share or path on the NAS | ZFS on the NAS | By the NAS | Media, downloads, documents: data that lives on the NAS anyway |

The cluster mounts the NAS over the storage network (`${NAS_HOST}`, `10.200.0.41`), and Ceph uses the same network between the nodes ([Hardware](../hardware/index.md#per-node)). The storage drivers are in [`kubernetes/apps/system`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/README.md): `csi-driver-nfs`, `csi-driver-smb`, `openebs` and `snapshot-controller`.

## Rook-Ceph

The default for anything an app can't lose. Every Ceph volume is replicated across nodes, can be snapshotted (`ceph-block-snapshot`, which kopiur backs up from) and expanded. [Rook-Ceph](ceph.md) has how the three releases fit together, the upgrade order, and the settings not to change.

## OpenEBS

`openebs-hostpath` writes to each node's `local-hostpath` Talos user volume: the rest of the system disk after the 120 GiB `EPHEMERAL` partition (the `UserVolumeConfig` in each [node file](https://github.com/qnimbus/home-lab/tree/main/kubernetes/talos/nodes)), so a full volume can't fill `/var` and trigger kubelet evictions. Everything in the chart but the local hostpath engine is switched off.

- **A volume is a directory on one node.** Its size is not enforced, it can't be expanded or snapshotted, and its pod can only run on that node.
- **A PV records its own absolute path**, so changing `basePath` only moves volumes created afterwards.
- **Who uses it:** every CNPG instance ([PostgreSQL](postgres.md)), which replicates and backs itself up, and kopiur's mover caches ([Backups](backups.md#sizing)).
- **The chart's VolumeSnapshot CRDs stay off** (`openebs-crds.csi.volumeSnapshots`): `snapshot-controller` owns them, and [only one release may own a CRD](../../reference/conventions/helm-crds.md#one-release-per-crd).

## The NAS

The cluster mounts datasets of the NAS over NFS and SMB. The datasets, their permissions and shares are set up in TrueNAS, not from this repository: [NAS Datasets](nas.md) lists them.

### The `nfs` StorageClass

`csi-driver-nfs` creates one NAS subdirectory per PVC under `/mnt/tank/Cluster/nfs`.

- **It is scratch space.** `reclaimPolicy: Delete` removes the PVC's NAS subdirectory with it, so nothing precious goes there. Data you can't lose gets a hand-written static PV with `Retain` (see [`default/paperless/app/pv.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/paperless/app/pv.yaml)).
- **Its export is dedicated** rather than shared with the hand-managed `/mnt/tank/Cluster` exports, because the provisioner deletes directories it thinks it owns.
- **Mount options mirror `/etc/nfsmount.conf`** in [`cluster.yaml.j2`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/cluster.yaml.j2), so CSI mounts behave like the direct NFS mounts.
- **`volumeBindingMode: Immediate`**, since NFS has no topology to wait for.

### The `nfs` component

[`components/nfs`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/nfs) gives an app a dedicated volume on the NAS through the `nfs` StorageClass, not on Ceph: a `PersistentVolumeClaim` named `nfs-${APP}`, `ReadWriteOnce`, of `${NFS_CAPACITY}`. Find what uses it with `grep -rl components/nfs kubernetes/apps --include=ks.yaml`.

Use it for an app's own data when that data is:

- **small**, a few GiB at most;
- **read-mostly**: settings and state that change now and then, not constantly, and no SQLite database the app keeps open;
- **rebuildable**: losing it means reconfiguring the app, not losing data you can't get back.

For data like this, Ceph's replication, snapshots and backups cost more than they're worth. Each `ceph-block` volume also adds Ceph client traffic on the nodes, which is a trigger for `CephNodeNetworkPacketDrops` on the nodes with `e1000e` NICs. The volume holds only the app's own state: large shared data, such as a media library or download staging area, belongs on a raw `type: nfs` mount in the HelmRelease.

**Not a good fit:**

- **Write-heavy workloads**: databases with steady write traffic (use [CNPG](postgres.md)), caches and queues (use `components/database/dragonfly`), and apps that constantly append to logs or rewrite files. Every write is a network round trip to the NAS.
- **An app with a live SQLite database, however small.** SQLite locks and unlocks its files on every transaction, and on NFS an unlock can block in the kernel (`nfs_iocounter_wait`) for 30 seconds or more while the mount itself answers in milliseconds, with no NFS timeouts and an idle NAS. The app hangs with it, which surfaces as probe timeouts and restarts. The size of the database and its write volume make no difference.
- **Data you can't lose**: this volume has no backups, and deleting the PVC deletes its data.
- **Performance-sensitive storage**: use `ceph-block`.

In the app's `ks.yaml`:

```yaml
spec:
  components:
    - ../../../../components/nfs
  dependsOn:
    - name: csi-driver-nfs # provides the nfs StorageClass
      namespace: system
  postBuild:
    substitute:
      APP: *app
```

In the app's `helmrelease.yaml` (app-template):

```yaml
defaultPodOptions:
  securityContext:
    fsGroup: 1000
    fsGroupChangePolicy: OnRootMismatch
    runAsGroup: 1000
    runAsUser: 1000
persistence:
  config:
    existingClaim: "nfs-${APP}"
    globalMounts:
      - path: /config
```

| Variable | Required | Default | Purpose |
| --- | --- | --- | --- |
| `APP` | yes | — | PVC name suffix (`nfs-${APP}`) |
| `NFS_CAPACITY` | no | `5Gi` | Requested size (NFS doesn't enforce it) |

- **Keep the default `Recreate` strategy.** The claim is `ReadWriteOnce`, which app-template's default fits: don't switch the controller to `RollingUpdate`.
- **Run every consumer as `1000:1000`**, so every directory on the NAS has the same owner.
- **No backups.** Nothing snapshots or backs up these PVCs.
- **Deleting the PVC deletes the data**, removing the component or pruning the app included: its subdirectory under `/mnt/tank/Cluster/nfs` goes with it.
- **Keep the write-heavy parts off the PVC.** Even in an app that fits, move frequently written paths onto node-local storage. For example, mount a log directory as an `emptyDir` so constant log appends never reach NFS.

### SMB

SMB has no StorageClass, because every share needs its own source path and credentials. A consumer writes a static PV with `driver: smb.csi.k8s.io`, `storageClassName: smb` on both PV and PVC (no such StorageClass exists; the matching name only pairs them for static binding), and `nodeStageSecretRef: system/smb-credentials`.

`smb-credentials` comes from an ExternalSecret, so it appears a moment after `csi-driver-smb` is installed. That Kustomization runs with `wait: true`, so a consumer that `dependsOn` it only mounts once the Secret exists.

### When the NAS is down

An app with a NAS mount hangs on a stale mount when the NAS stops answering. The [`keda/nfs-scaler` and `keda/smb-scaler`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/keda/README.md) components scale such an app to zero instead, driven by blackbox-exporter's TCP probes of the NAS's NFS (`:2049`) and SMB (`:445`) ports, and back up when the probe recovers.

**They watch the NFS and SMB services, not a share or export.** The probe only checks that the port accepts a connection. An export or share that is disabled, renamed or refuses access while its service still runs doesn't scale anything down: a running app keeps failing on its mount, and a new pod stays in `ContainerCreating`. To take one dataset offline on purpose, stop the apps that use it first.

## Pages in this section

- [Rook-Ceph](ceph.md): the Ceph cluster, its upgrades and the settings not to change
- [Backups](backups.md): what is backed up where, and the kopiur component
- [NAS Datasets](nas.md): what is on the NAS, its permissions and shares, its snapshots and off-site backups
- [PostgreSQL](postgres.md): a CNPG cluster per app, its backups, and the database operators
