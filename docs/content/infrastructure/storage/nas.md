---
description: The NAS's datasets, who can reach them and with which permissions, and their snapshots and off-site backups
---

# NAS Datasets

The [NAS](../hardware/index.md#nas) has one ZFS pool, `tank`, with a dataset per kind of data. Datasets, permissions, shares, snapshots and off-site tasks are all set up in TrueNAS, not from this repository, so this page is their only record: **change it together with the NAS.**

How the cluster mounts the NAS is on [Storage](index.md#the-nas).

## Datasets

| Dataset | Holds | ACL type | Owner | Reached over |
| --- | --- | --- | --- | --- |
| `AI/models` | Models for the [llama.cpp stack](../../platforms/docker/index.md) | POSIX | `apps:builtin_administrators` | Local, read-only in the containers |
| `Apps` | Data of apps that run on the NAS, one `<app>/` each | POSIX | `apps:builtin_administrators` | Local |
| `Apps/garage` | The buckets of [Garage](../../platforms/docker/index.md#03-garage), in `meta/` and `data/`. A dataset of its own for its snapshots | POSIX | `apps:builtin_administrators` | Local, through Garage's S3 API |
| `Apps/zot` | The image cache of [zot](../../platforms/docker/index.md#04-zot). A dataset of its own for its 100 GiB refquota, a limit on its own data that doesn't count snapshots | POSIX | `apps:builtin_administrators` | Local, through zot |
| `Backup` | Nothing itself, only the datasets below | NFSv4 | `root:builtin_administrators` | Local |
| `Backup/Apps` | Backups the cluster's apps write, one `<app>/` each | NFSv4 | `kubernetes:kubernetes` | NFS |
| `Backup/Database` | [Postgres dumps](postgres.md#nas-dumps), one `<app>/` each | NFSv4 | `kubernetes:kubernetes` | NFS |
| `Backup/Devices` | Backups of computers and other devices, one folder each. For now only a `README.md` | NFSv4 | `root:builtin_administrators` | SMB |
| `Backup/Kopiur` | The [kopiur repository](backups.md#the-repository-on-the-nas) | NFSv4 | `kubernetes:kubernetes` | NFS |
| `Cluster/nfs` | Volumes of the [`nfs` StorageClass](index.md#the-nfs-storageclass) | POSIX | `kubernetes:kubernetes` | NFS |
| `Documents` | The Paperless documents | NFSv4 | `root:builtin_administrators` | SMB |
| `Homes` | Home directories of the NAS's users | NFSv4 | `root:root` | Local |
| `Media` | Downloads and the media library | NFSv4 | `apps:builtin_users` | SMB and NFS |
| `Photos` | Photos | NFSv4 | `root:builtin_administrators` | SMB |
| `Tools` | Scripts, and the [TrueCloud patch](#off-site-backups) | POSIX | `root:apps` | Local |
| `truecloud-cache` | Cache of the off-site tasks | POSIX | `root:root` | Local |
| `Unsorted` | Old data, still to be sorted | NFSv4 | `root:builtin_administrators` | SMB |

TrueNAS creates and manages three more datasets itself. Leave them alone: don't share them, snapshot them or put data in them.

- **`ix-apps`**, mounted at `/mnt/.ix-apps`: Docker's images, containers and volumes, for the [Compose stacks](../../platforms/docker/index.md).
- **`.system`**: TrueNAS's own logs, configuration database and Samba state.
- **`.ix-virt`**: TrueNAS's virtual machines and containers. Empty, because none run.

### Where new data goes

- **Name a dataset after the data, not the app that uses it:** `Documents`, not `Paperless`. The data outlives the app, and another app may use it too.
- **`Apps` is only for apps that run on the NAS as a [Docker stack](../../platforms/docker/index.md).** An app in the cluster gets no folder there. Its own data lives in a cluster volume, and its backups go under `Backup`. Data that people use as well, such as `Media` and `Documents`, gets a dataset named after what it holds.
- **`Backup` holds only copies of data that also exists somewhere else.** Its snapshots, and how long they are kept, assume that the original is elsewhere. Data that exists only on the NAS gets a dataset of its own, outside `Backup`, with snapshots and an off-site task of its own.
- **Each device that backs up to the `Devices` share gets its own NAS user, and a folder only that user can write to.** A device infected with ransomware can then encrypt or delete its own backups, but not another device's.
- **Give the cluster access as the `kubernetes` user, never through a group of people.** It is in no group but its own, so access for `builtin_users` never reaches the cluster by accident. A share it mounts gets `kubernetes` in its share ACL, and each folder it uses an ACL entry for it.
- **Downloads stay in `Media` (`Media/downloads`), next to the library.** Sonarr, Radarr and Lidarr move a finished download into `tv`, `movies` or `music`, which is instant inside one dataset. Between two datasets, a move becomes a full copy and a hardlink fails.
- **Over NFS, a child dataset shows up as an empty folder.** The NAS exports without `crossmnt`, so a client never sees into a dataset below the exported one. That's why the apps backing up to `Backup/Apps` each get a folder in it, not a child dataset. On the NAS itself child datasets work normally, which is why `Apps/garage` and `Apps/zot` can be datasets of their own.

## Permissions

### Users and groups

| Name | ID | For |
| --- | --- | --- |
| `apps` | 568 | Containers on the NAS, and everything written to `Media` over NFS |
| `kubernetes` | 3001 | The cluster, over NFS and SMB. Can't log in to a shell |
| `builtin_administrators` | group 544 | Administrators |
| `builtin_users` | group 545 | People with SMB access. Not the cluster: `kubernetes` gets entries of its own |

### Which ACL type

The type is set per dataset. Despite the name, NFSv4 ACLs have nothing to do with NFS exports: both types work over NFS, SMB and locally.

| Data | ACL type | ACL mode | Why |
| --- | --- | --- | --- |
| Shared over SMB only | NFSv4 | `restricted` | Maps onto Windows permissions, and `chmod` can't change the ACL |
| Written over NFS | NFSv4 | `passthrough` | Clients that run `chmod` keep working |
| App data on the NAS | POSIX | `discard` | Container images expect ordinary Linux permissions, and often run `chmod` or `chown` |

For data only reached over NFS, either type works: every client is mapped to one user. File names are case-insensitive in `Backup/Devices`, `Documents` and `Homes`, the TrueNAS default for SMB, and case-sensitive everywhere else. That can only be chosen when a dataset is created.

Don't change the type of a dataset that holds data: its ACLs don't carry over.

### ACLs per dataset

Every entry allows; there are no deny entries. _Inherited_ means new files and folders get the entry too.

| Dataset | Owner | Group | Others | Inherited |
| --- | --- | --- | --- | --- |
| `Homes` | Full | Modify | `builtin_users`: Modify, `builtin_administrators`: Full | Yes |
| `Media` | Full | Full | Everyone: Read | Yes |
| `Backup`, `Backup/Devices`, `Photos`, `Unsorted` | Full | Full | None | Yes |
| `Backup/Apps`, `Backup/Database`, `Backup/Kopiur` | Full | Read | None | Yes |
| `Cluster/nfs` | rwx | r-x | None | No |
| `Apps`, `AI/models` | rwx | rwx | Everyone: r-x | Yes |
| `Tools` | rwx | r-x | Everyone: r-x | Yes |

### Documents

The originals in `media` can't be recreated, so only Paperless can change them. People add documents through `consume`.

| Folder | `root` (owner) | `builtin_administrators` | `kubernetes` (Paperless) | `builtin_users` | Inherited |
| --- | --- | --- | --- | --- | --- |
| Top folder | Full | Read | Read | Read | Only `root` |
| `consume` | Full | Modify | Modify | Modify | Yes |
| `export` | Full | Modify | Modify | None | Yes |
| `media` | Full | Read | Modify | None | Yes |

!!! warning "Don't apply permissions recursively from the top folder"

    The TrueNAS UI offers it when saving an ACL. It would replace the ACLs of all three folders with the top folder's.

### Reading and changing an ACL

`getfacl` and `ls -l` only show an approximation of an NFSv4 ACL. On the NAS:

```sh
sudo nfs4xdr_getfacl -v /mnt/tank/Documents/media              # the full ACL, in words
sudo midclt call filesystem.getacl /mnt/tank/Documents/media true | jq   # the same, as JSON
```

The JSON's `acl` list is what `filesystem.setacl` takes as `dacl`, so save it before changing an ACL.

## Shares

### SMB

| Share | Path | Used by |
| --- | --- | --- |
| `Devices` | `/mnt/tank/Backup/Devices` | Administrators |
| `Documents` | `/mnt/tank/Documents` | People, and Paperless through a [static PV](index.md#smb) |
| `Media` | `/mnt/tank/Media` | People |
| `Photos` | `/mnt/tank/Photos` | Administrators |
| `Unsorted` | `/mnt/tank/Unsorted` | Administrators |

The `Documents` share only lets in `builtin_users` and the `kubernetes` user (for Paperless), and `Devices`, `Photos` and `Unsorted` only `builtin_administrators`. The other shares allow everyone, so there the ACL alone decides. `Media` has the _Multi-protocol_ purpose, because NFS clients write to the same files; the others have the default one.

### NFS

| Export | Every client becomes | Used by |
| --- | --- | --- |
| `/mnt/tank/Backup/Apps` | `kubernetes:kubernetes` | Backups made by Plex, Sonarr, Radarr, Lidarr, Prowlarr and SABnzbd |
| `/mnt/tank/Backup/Database` | `kubernetes:kubernetes` | Postgres dumps |
| `/mnt/tank/Backup/Kopiur` | `kubernetes:kubernetes` | [kopiur](backups.md#kopiur) |
| `/mnt/tank/Cluster/nfs` | `kubernetes:kubernetes` | `csi-driver-nfs` |
| `/mnt/tank/Media` | `apps:builtin_administrators` | Plex, Sonarr, Radarr, Lidarr, SABnzbd, SoulSync, slskd, qBittorrent, Navidrome and Audiobookshelf |

- **Exports are only open to the storage network**, `10.200.0.0/24`.
- **The exports under `Backup` work although `Backup` itself is closed to `kubernetes`**: a client mounts the dataset directly. TrueNAS may refuse to save an ACL there because of it; `"options": {"validate_effective_acl": false}` on `filesystem.setacl` skips that check.
- **They use _Mapall_, not _Maproot_.** Maproot only maps root, and the cluster's pods run as many different users, which the NAS would refuse.

## Snapshots

Snapshots undo a mistake, but are on the same pool as the data. All are taken at 00:00, the monthly ones on the 1st. Times on this page are the NAS's own, `Europe/Amsterdam`.

| Dataset | Daily, kept | Monthly, kept |
| --- | --- | --- |
| `Apps/garage` | 10 days | — |
| `Backup/Apps`, `Backup/Database`, `Backup/Kopiur` | 10 days | — |
| `Backup/Devices` | 10 days | 1 year |
| `Documents` | 10 days | 1 year |
| `Homes` | 10 days | 1 year |
| `Media` | 1 week | — |
| `Photos` | 10 days | 1 year |
| `Unsorted` | 10 days | 1 year |

The other datasets have no snapshots: `AI/models` and `Cluster/nfs` hold nothing that can't be downloaded or rebuilt.

To get a file back, copy it from `/mnt/tank/<dataset>/.zfs/snapshot/<snapshot>/`. Don't roll back the dataset: that undoes everything written to it since.

## Off-site backups

TrueCloud Backup tasks (_Data Protection_ in TrueNAS) send these datasets to Backblaze B2, each to a bucket of its own or to its own folder in one. All but one run nightly. They run [restic](https://restic.net), which encrypts on the NAS and only uploads what changed.

| Task | Dataset | Bucket | When | Keep last |
| --- | --- | --- | --- | --- |
| `B2 - Unsorted` | `Unsorted` | `vwn-io-truenas-unsorted` | 00:05 | 3 |
| `B2 - Photos` | `Photos` | `vwn-io-truenas-photos` | 01:05 | 3 |
| `B2 - Documents` | `Documents` | `vwn-io-truenas-documents` | 01:45 | 30 |
| `B2 - Backup Apps` | `Backup/Apps` | `vwn-io-truenas-backup-apps` | 03:15 | 7 |
| `B2 - Backup Kopiur` | `Backup/Kopiur` | `vwn-io-truenas-backup-kopiur` | 03:30 | 7 |
| `B2 - Backup Devices` | `Backup/Devices` | `vwn-io-truenas-backup-devices` | 03:45 | 7 |
| `B2 - Backup Database` | `Backup/Database` | `vwn-io-truenas-backup-database` | 04:30 | 7 |
| `B2 - Apps Garage` | `Apps/garage` | `vwn-io-truenas-apps`, folder `/garage` | Every 2 hours | 84 |

**No other dataset is copied off-site**, `Homes`, `Media` and `Cluster/nfs` included. [Restoring after losing the NAS](../../operations/runbooks/losing-the-nas.md) has how to use these copies.

All tasks use the `Backblaze B2` credentials, folder `/` unless the table says otherwise, a snapshot of the dataset, and the cache in `truecloud-cache`. Each has its own restic password, kept in 1Password: without it the bucket can't be read.

- **_Keep last_ counts runs, not days or changes.** A run that finds nothing new is a copy too, so 3 on a nightly task goes back three nights. Every copy shares its unchanged data with the others, so a higher number only costs the space of what changed or was deleted in between.
- **B2 needs a patch.** TrueNAS itself only offers Storj for these tasks. [truenas-truecloud-patch](https://github.com/sudolulo/truenas-truecloud-patch), in `Tools`, adds B2 and is applied again at every boot. Check that the tasks still run after every TrueNAS update.
- **The nightly tasks avoid 02:00–03:00**, the hour that is skipped or repeated when the clocks change. `B2 - Backup Database` runs after the Postgres dumps, which start at 03:00 in winter and 04:00 in summer.
- **A task doesn't back up child datasets.** With _Use snapshot_ on, restic reads the snapshot of the dataset that holds the source path, and a child dataset appears there as an empty folder, without an error. So every dataset gets a task of its own: `Apps/garage` has one, `Apps` has none, and `Apps/zot` needs none because its cache refills itself. A later app in `Apps` whose data must be kept gets its own dataset and task, with `/<app>` as the folder in `vwn-io-truenas-apps`.
- **restic refuses to back up an empty folder**, so `Backup/Devices` keeps its `README.md` until it holds a device's backup.
- **A bucket can't be renamed.** After renaming a dataset, a bucket with the new name means a new restic repository, which uploads the whole dataset again; the old bucket keeps its data until it is deleted.
- **Each run reads the whole dataset**, changed or not, because every run starts from a new snapshot path. That is why the NAS is busy, and its CPU warm, after midnight.

## The TrueNAS configuration

The users, shares, tasks, cron jobs, network settings and saved credentials are in TrueNAS's own configuration, on its boot disk. A copy is in 1Password, item `truenas-config` in `homelab-restricted`. It doesn't hold the pool, the datasets, their ACLs or any data.

**Save a new copy after changing any of those, and after every TrueNAS update.** Nothing does it automatically:

1. _System → General Settings → Manage Configuration → Download File_, with _Export Password Secret Seed_ on. Without the seed, the saved passwords and keys can't be read back.
2. Replace the copy, and delete the file: with the seed, anyone who has it can read those passwords.

    ```sh
    op document edit truenas-config <file> --vault homelab-restricted --file-name "$(basename <file>)"
    ```

## Cron jobs

| Job | Runs | Command |
| --- | --- | --- |
| `Remove empty kopiur folders` | 00:00 on the 1st, as `root` | `find /mnt/tank/Backup/Kopiur -mindepth 2 -type d -empty -mmin +1440 -delete` |
| `S.M.A.R.T. Test: Hourly SMART test of NVMEs` | Every hour at :00, as `root`, output hidden | `midclt call disk.smart_test SHORT '[...]'`, with the serials of the two Samsung 990 PRO disks of the special vdev |

Kopia deletes a file but never the folder it was in, so the repository's two levels of folders fill up with empty ones, about 260,000 in its first three months. The job only removes folders that have been empty and unchanged for a day, and kopia creates a folder again when it needs it. Errors are mailed; normal output is not.

## Init scripts

TrueNAS runs these at every boot (_System → Advanced Settings → Init/Shutdown Scripts_). The disabled ones there are kept for reference and don't run.

| Script | When | What it does |
| --- | --- | --- |
| `TrueCloud provider patch (S3/B2)` | Pre Init | Runs `/mnt/tank/Tools/truenas-truecloud-patch/patch/apply.sh`, which adds B2 to the off-site tasks ([Off-site backups](#off-site-backups)) |
| `Let node-exporter read the CPU energy counters (RAPL)` | Post Init | `chmod o+r` on the two `intel-rapl` `energy_uj` files, so node-exporter can report the CPU's power ([`observability/README.md`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md)) |
| `Reserve ZFS ARC cache minimum 14GiB` | Post Init | Sets `zfs_arc_sys_free` to 14 GiB, so the ARC shrinks before a model load runs the NAS out of memory ([llama.cpp Tuning](../../platforms/docker/llama-tuning.md#the-memory-zfs-keeps-free)) |

## Renaming a dataset

The TrueNAS UI can't. A rename is instant and keeps the data and its snapshots, but shares, tasks and mounts keep the old path:

1. Stop what uses the dataset, and pause its off-site task.
2. Check where its ACL settings come from: `zfs get acltype,aclmode,aclinherit tank/<dataset>`. If they are inherited and the dataset moves to another parent, set them on the dataset itself first, or it takes over the new parent's and its ACLs stop working.
3. Rename it:

    ```sh
    sudo midclt call pool.dataset.rename tank/<old> '{"new_name": "tank/<new>", "force": true}'
    ```

4. Point its share, snapshot tasks and off-site task at the new path, and the manifests that mount it. A static PV can't change its source: it needs a new PV and PVC.
