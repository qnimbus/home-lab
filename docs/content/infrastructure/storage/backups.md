---
description: What is backed up, where to and how often, and the kopiur component that backs up app volumes
---

# Backups

| What | Tool | Destination | When (UTC) | Kept |
| --- | --- | --- | --- | --- |
| App volumes (`components/kopiur/backup`) | [kopiur](https://github.com/home-operations/kopiur) (kopia) | NAS, `/mnt/tank/Backup/Kopiur` | Hourly, at a stable minute per app | 24 hourly, 7 daily, 4 weekly, and always the latest 3 |
| Postgres base backups and WAL ([PostgreSQL](postgres.md#backups)) | CNPG, Barman Cloud plugin | Garage on the NAS, `cnpg` bucket; copied to B2 every 2 hours | Base backup daily at a time per app (`POSTGRES_BACKUP_SCHEDULE`, default 04:40), mail-archiver's weekly; WAL continuously | 14 days by default, mail-archiver 7 |
| Postgres dumps ([PostgreSQL](postgres.md#nas-dumps)) | `pg_dump` CronJob | NAS, `/mnt/tank/Backup/Database` | Daily at 02:00 | 7 daily, 4 weekly, 6 monthly |
| The gateways' TLS certificates | `PushSecret` | 1Password | On every change | Until deleted by hand |

Everything else in the cluster is in Git, or rebuilt from it. Data on `nfs` volumes and `openebs-hostpath` volumes is not backed up ([Storage](index.md)).

The NAS takes daily snapshots of the kopiur repository and the Postgres dumps, and copies both to B2 every night. [NAS Datasets](nas.md#off-site-backups) has those tasks, and what protects the NAS's own data. After losing the NAS, follow [Restoring after losing the NAS](../../operations/runbooks/losing-the-nas.md).

## Kopiur

Every backed-up app volume in the cluster comes from the [`kopiur/backup`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/kopiur/backup) component. It gives an app a persistent volume that is backed up hourly to the NAS and refilled from the latest backup when it is created:

```sh
grep -rl components/kopiur/backup kubernetes/apps --include=ks.yaml   # every app that uses it
```

To put a volume back to an earlier backup, see the runbook [Restoring a volume](../../operations/runbooks/restoring-a-volume.md). To empty one, see [Wiping a volume](../../operations/runbooks/wiping-a-volume.md).

The operator and the `nas` `ClusterRepository` are in [`system/kopiur`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/kopiur).

### What it creates

| Resource | Name | Purpose |
| --- | --- | --- |
| `PersistentVolumeClaim` | `${KOPIUR_CLAIM}` | The app's volume. Create-once, populated by the `Restore` |
| `Restore` | `${KOPIUR_CLAIM}` | Volume populator: fills a new claim from the latest snapshot, or leaves it empty |
| `SnapshotPolicy` | `${KOPIUR_CLAIM}` | What to back up, to the `nas` ClusterRepository, and how long to keep it |
| `SnapshotSchedule` | `${KOPIUR_CLAIM}` | When: hourly by default |
| _(by the operator)_ | `kopiur-cache-<claim>` | The mover's kopia cache, a claim the operator creates from the policy |

### Usage

In the app's `ks.yaml`:

```yaml
spec:
  components:
    - ../../../../components/kopiur/backup
  postBuild:
    substitute:
      APP: *app
```

and in its HelmRelease:

```yaml
persistence:
  data:
    existingClaim: "${KOPIUR_CLAIM:=${APP}}"
```

No `dependsOn` on kopiur: see the [`add-app` skill](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-app/SKILL.md).

| Variable | Default | Purpose |
| --- | --- | --- |
| `APP` | — | Required. Names everything unless `KOPIUR_CLAIM` is set |
| `KOPIUR_CLAIM` | `${APP}` | Claim name. Snapshots are keyed on it, so a new name restores an empty volume |
| `KOPIUR_CAPACITY` | `5Gi` | Size of the app's volume |
| `KOPIUR_ACCESSMODES` | `ReadWriteOnce` | Access mode of the app's volume |
| `KOPIUR_STORAGECLASS` | `ceph-block` | Storage class of the app's volume |
| `KOPIUR_COPYMETHOD` | `Snapshot` | `Direct` for storage without CSI snapshots (`openebs-hostpath`, `nfs`, static PVs) |
| `KOPIUR_SNAPSHOTCLASS` | `ceph-block-snapshot` | VolumeSnapshotClass used by `Snapshot` |
| `KOPIUR_SCHEDULE` | `H * * * *` | Cron. `H` hashes the schedule's identity into a stable minute |
| `KOPIUR_MOVER_UID` / `_GID` | `1000` | Must match the pod's `runAsUser`/`runAsGroup`, so files are read and restored as the app |
| `KOPIUR_CACHE_CAPACITY` | `5Gi` | Size of the mover's cache claim. See [Sizing](#sizing) |
| `KOPIUR_CACHE_STORAGECLASS` | `openebs-hostpath` | Storage class of the cache claim: node-local, kept off replicated storage |

### Before a risky upgrade

Backups are hourly, so an upgrade that breaks the volume loses at most the hour before it. Retention can expire the last backup from before the upgrade within hours, though, and an upgrade that rewrites the app's data (a database migration on its SQLite file) may only show its damage later. Before merging such a pull request, take a backup that retention keeps with [`just k8s kopiur backup <ns> <app>`](../../reference/just-recipes.md#just-k8s-kopiur), and delete its `Snapshot` once the upgrade has held.

kopiur's `SnapshotPolicy.spec.trigger.manual` and `readiness.mode: RunOutcome` can make Flux take that backup before every image change and wait for it. They are left off: the backup has to finish before the app rolls out, which needs each app split into a storage and an app Kustomization with the image reference in `postBuild.substitute`, out of reach of Renovate's native managers. And a failing backup would then block every change to the app, its fix included. The chart's alerts already report failing backups.

### Sizing

**The cache claim's size doesn't follow the app's volume.** `KOPIUR_CACHE_CAPACITY` is `5Gi` for every app, whatever its `KOPIUR_CAPACITY` is:

- **What the cache holds.** Pieces of the repository on the NAS that kopia fetched during a run: mostly indexes and metadata on a backup, data blocks on a restore. It is not a copy of the app's volume, so a large volume doesn't need a large cache.
- **The claim's size is not a limit.** `openebs-hostpath` is a plain directory on the node, so nothing stops kopia writing more than the claim's `5Gi`.
- **The cache budgets are the limit.** kopia prunes its cache to a content budget and a metadata budget. This component sets neither (`contentCacheSize`/`metadataCacheSize`, or the older `contentCacheSizeMb`/`metadataCacheSizeMb`). With no budget set, kopiur derives both from the cache claim's capacity: 60% for content and 15% for metadata, about 3 GiB and 768 MiB of a `5Gi` claim.
- **When to raise `KOPIUR_CACHE_CAPACITY`.** Only for an app whose backups or restores fail for lack of cache space. A larger claim gives kopia larger budgets.
- **Why it doesn't default to `KOPIUR_CAPACITY`.** The app's volume (`ceph-block`) can be expanded later, and the cache claim (`openebs-hostpath`) can't. Tying the two together would leave the cache behind whenever the volume grows.

**Raising `KOPIUR_CACHE_CAPACITY` doesn't grow an existing cache claim.** kopiur grows a cache claim whose StorageClass allows expansion and never shrinks one. `openebs-hostpath` doesn't allow it, so a raise only gets a `CachePvcExpansionNotAllowed` Warning event on the `SnapshotPolicy`, and a lower value a `CachePvcShrinkRefused` one. The budgets are sized to the smaller of the spec and the claim, so neither breaks a backup. To apply the new size, delete `kopiur-cache-<claim>` between runs: it is only a cache, and the next mover gets a fresh one.

**Raising `KOPIUR_CAPACITY` does not resize a live volume.** The claim is labelled `kustomize.toolkit.fluxcd.io/ssa: IfNotPresent` (its `dataSourceRef` is immutable), so Flux never re-applies it. The new number only takes effect when the claim is next created. To grow the live one as well:

```sh
kubectl patch pvc <claim> -n <namespace> --type merge \
  -p '{"spec":{"resources":{"requests":{"storage":"<size>"}}}}'
```

!!! warning "Keep the claim declared"

    Dropping the component from a Kustomization lets Flux prune the volume.

### Files rewritten in place

kopia skips reading a file whose size and modification time match the previous snapshot, and reuses the old content. A program that overwrites a file in place without moving its mtime is therefore backed up stale, and the backup still reports success. A CSI snapshot (`copyMethod: Snapshot`) doesn't help: the comparison is against the previous kopia snapshot. kopiur confirmed this for MariaDB/InnoDB, whose redo log and Aria logs are rewritten in place while their mtime stays old.

No app on this component needs a fix. Their databases are SQLite, which writes through `write()` and so updates the mtime. The apps with a real database server (`firefly`, `litellm`, `n8n`, `paperless`) use the [postgres component](postgres.md), which CNPG backs up with Barman, not kopia.

An app that keeps such files on its volume (MariaDB/MySQL, or anything that preallocates a file and writes to it through `mmap`) needs `SnapshotPolicy.spec.upload.forceHashPercent: 100`. kopia then re-reads and re-hashes every file on every run. Lower values pick files at random and only bound how long one can stay stale. The cost is a full read of the volume per backup; unchanged data is still not uploaded again. Turn it on only for the app that needs it: set in the component, every app would pay that cost. Add this patch to `app/kustomization.yaml` in the app's folder:

```yaml
patches:
  - patch: |-
      - op: add
        path: /spec/upload/forceHashPercent
        value: 100
    target:
      group: kopiur.home-operations.com
      kind: SnapshotPolicy
```

!!! warning "Don't put this patch in `ks.yaml`"

    A `spec.patches` in an app's `ks.yaml` is **silently dropped**, because `cluster-apps` replaces that list with its own. The backups would go on reporting success while holding stale files.

`--force-hash` can't go in `kopiaArgs`: kopiur's webhook refuses any flag it already sets from a field.

## The repository on the NAS

The `nas` `ClusterRepository` is a kopia repository on the NAS's NFS export `/mnt/tank/Backup/Kopiur`, open to every namespace. Full maintenance runs daily around 03:00, quick maintenance hourly.

- **The controller mounts the repository too** (`/repository`, the same path as the ClusterRepository), because it runs catalog scans and maintenance in-process.
- **Mover UIDs don't reach the NAS.** The export is Mapall to the TrueNAS `kubernetes` user (3001), so neither the controller's UID nor each mover's UID reaches the NAS. Movers run as the app's own UID (`KOPIUR_MOVER_UID/GID`) to read and restore its files with the right owner, and kopia's `0600` repository files stay readable across them. Maproot is not enough.
- **Movers have memory requests but no limit**, since memory scales with app data and a limit would kill large backups mid-run.
- **The namespace needs no repository credentials.** `credentialProjection` copies `kopiur-repository-secret` from `system` into every namespace that backs up, for each mover run.
- **`identityDefaults` is pinned to kopiur's own defaults** (`policyName@namespace`). Changing it once snapshots exist forks the backup history.
- **The `kopiur` 1Password item feeds two Secrets with named fields, not `extract`:** `KOPIA_PASSWORD` for the repository and `username`/`password` for the UI. The projected Secret must hold the repository password and nothing else.

```bash
just k8s kopiur snapshots <ns>                     # kopiur snapshots in a namespace, oldest first
just k8s kopiur backup <ns> <app>                  # a backup now, kept until you delete it
just k8s view-secret system nas-kopia-ui-secret    # Kopia UI login
```

### The Kopia UI

The Kopia UI at `kopia.${DOMAIN_CLUSTER}` (`spec.server` on the repository) is writable, so anyone with its login can delete backups. It's there for what kopiur won't do: kopiur keeps an old claim's snapshots and policies after a rename (see [Renaming an app](postgres.md#renaming-an-app)).

- **Don't edit the per-source policies there.** kopiur deletes each one and writes it again from its `SnapshotPolicy` before every backup, so a change made in the UI is gone after the next run.
- **Don't use its New Snapshot button.** The UI's own kopia identity is `nonroot@<pod name>`, so the snapshot is filed under a name that changes with every restart and no `SnapshotPolicy` manages. Take a one-off backup with `just k8s kopiur backup` instead.

The [Restoring a volume](../../operations/runbooks/restoring-a-volume.md) runbook will have how to restore one, and [KB-006](../../operations/troubleshooting/kb/006-kopiur-mover-uid-change.md) what happens after a mover UID change.
