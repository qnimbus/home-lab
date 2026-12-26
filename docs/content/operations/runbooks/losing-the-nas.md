---
description: What to do after losing the NAS or its pool, and how to restore a database from the copies in Backblaze B2
---

# Restoring After Losing the NAS

For when the NAS or its pool `tank` is gone and won't come back with its data.
What is left is in Backblaze B2: the datasets in the
[off-site backups](../../infrastructure/storage/nas.md#off-site-backups) table.
Everything else on the NAS is lost, `Homes`, `Media` and `Cluster/nfs`
included.

## First: what is really lost

**The cluster's databases and app volumes aren't on the NAS**, only their
backups are. They keep running without it, so don't delete or recreate a
`Cluster` or a PVC that still works: until the backups are back, nothing can
refill it.

```bash
kubectl get clusters.postgresql.cnpg.io -A
kubectl get pvc -A | grep -v Bound
```

- **Every database is healthy:** only the NAS needs restoring. Take a dump of
  each one now, to the workstation, since there are no fresh backups:
  `just k8s database dump <namespace> <app>`. Then go to
  [Rebuild the NAS](#rebuild-the-nas).
- **A database is lost too:** pick a route.

| Route | Needs | Loses |
| --- | --- | --- |
| [Rebuild the NAS](#rebuild-the-nas), then [recover from Garage](#recover-the-databases-from-garage) | A working NAS | Up to 2 hours |
| [Garage on another machine](#garage-on-another-machine), then the same | A Linux machine with Docker that the nodes can reach | Up to 2 hours |
| [A dump](#restore-a-database-from-a-dump) | Only a workstation | Up to a day |

**Databases can fill their disks while Garage is away.** A database keeps
every WAL file it can't archive, and its `openebs-hostpath` volume has no size
limit, so the node's disk fills up. `WALArchiveBacklog` fires first. Watch the
nodes' disks if it takes days.

## What you need

- 1Password, item `truenas-config` in `homelab-restricted`: the
  [TrueNAS configuration](../../infrastructure/storage/nas.md#the-truenas-configuration),
  with its secret seed.
- 1Password, item `BackBlaze B2` in `homelab`: a read-only B2 key in the
  section `B2 Application key`, and the restic password of each task in its
  own section. Without that password a bucket can't be read. A lost B2 key can
  be replaced: create a new one in the Backblaze web console.
- 1Password, item `garage`: `RPC_SECRET` and `ADMIN_TOKEN`.
- restic, for reading B2 without TrueNAS: `mise exec restic -- restic`.

## Rebuild the NAS

1. **Install TrueNAS**, the version in the configuration file's name or newer.
2. **Upload the configuration** (_System → General Settings → Manage
   Configuration → Upload File_):

    ```bash
    op document get truenas-config --vault homelab-restricted --out-file nas-config.tar
    ```

    TrueNAS restarts with its old addresses, users, shares, tasks, cron jobs
    and B2 key. The mounts and the backups need the addresses `10.10.0.41` and
    `10.200.0.41`: with other network cards, set them again. Delete the file
    from the workstation afterwards.

3. **Turn off every B2 task** (_Data Protection_). A task that runs before its
   dataset is restored backs up the empty one, and _Keep last_ then removes the
   good copies.
4. **Create the pool and its datasets.** The configuration has neither:
    1. If the old `tank` is still listed as offline, disconnect it with
       **_Delete saved configurations_ off**. On, it deletes every share and
       task that uses the pool; off, it only disables them.
    2. Create the pool `tank`, and the datasets with their ACLs from
       [NAS Datasets](../../infrastructure/storage/nas.md).
    3. Turn the shares on again.
    4. Install the
       [TrueCloud patch](https://github.com/sudolulo/truenas-truecloud-patch)
       from GitHub in `/mnt/tank/Tools/truenas-truecloud-patch`, where the
       init script expects it. Without it TrueNAS can't use B2 for these tasks.

    Without the configuration, set up the users, exports, snapshot tasks and
    B2 tasks by hand from that same page, with a new B2 key that can write.

5. **Restore the datasets** from each task's snapshots. For the cluster:
   `Apps/garage` first, then `Backup/Kopiur`, `Backup/Database` and
   `Backup/Apps`. Check that `meta/` and `data/` are directly in
   `/mnt/tank/Apps/garage`, owned by `apps` (568).
6. **Start the stacks:** `just bootstrap nas`
   ([Bootstrap](bootstrap.md#the-nas)). doco-cd then deploys Garage on the
   restored folder.
7. **Check Garage:** `docker exec garage /garage bucket info cnpg` on the NAS
   shows the bucket with its objects.
8. **Recover the lost databases**, if any: [below](#recover-the-databases-from-garage).
9. **Take a base backup of every database**, the ones that kept running
   included: `just k8s db-backup <namespace> <app>`. The WAL archived after
   the last copy to B2 is gone, so no restore can get past that gap from an
   older base backup.
10. **Turn the B2 tasks and the snapshot tasks on.**

## Garage on another machine

For a database that can't wait for the NAS. The machine needs Docker, an x86-64
CPU (Garage's LMDB database
[doesn't move between architectures](https://garagehq.deuxfleurs.fr/documentation/reference-manual/configuration/))
and an address the nodes can reach. WSL's own address isn't one.

1. Load the B2 key and the password of the `Apps` section:

    ```bash
    export B2_ACCOUNT_ID="$(op read 'op://homelab/BackBlaze B2/B2 Application key/keyID')"
    export B2_ACCOUNT_KEY="$(op read 'op://homelab/BackBlaze B2/B2 Application key/applicationKey')"
    export RESTIC_PASSWORD="$(op read 'op://homelab/BackBlaze B2/Apps/password')"
    export RESTIC_REPOSITORY=b2:vwn-io-truenas-apps:garage
    ```

2. Restore the newest copy. `--no-lock` is needed because the key is
   read-only, and restic otherwise writes a lock file to the bucket:

    ```bash
    mise exec restic -- restic --no-lock snapshots
    mise exec restic -- restic --no-lock restore latest --target ~/garage-restore
    ```

3. Start Garage on it from the repository root, with the image from the
   [compose file](https://github.com/qnimbus/home-lab/blob/main/docker/nas/03-garage/docker-compose.yaml).
   The restored `meta/` holds the node's identity, its buckets and its keys,
   so nothing has to be created:

    ```bash
    export GARAGE_RPC_SECRET="$(op read 'op://homelab/garage/RPC_SECRET')"
    export GARAGE_ADMIN_TOKEN="$(op read 'op://homelab/garage/ADMIN_TOKEN')"
    image="$(yq '.services.garage.image' docker/nas/03-garage/docker-compose.yaml)"
    docker run -d --name garage-restore --user "$(id -u):$(id -g)" -p 3900:3900 \
      -e GARAGE_RPC_SECRET -e GARAGE_ADMIN_TOKEN \
      -v "$PWD/docker/nas/03-garage/config/garage.toml:/etc/garage.toml:ro" \
      -v ~/garage-restore/meta:/var/lib/garage/meta \
      -v ~/garage-restore/data:/var/lib/garage/data \
      "$image" /garage server --single-node
    docker exec garage-restore /garage bucket info cnpg
    ```

4. Point the cluster at it: set `endpointURL` in
   [`objectstore.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/database/postgres/objectstore.yaml)
   to `http://<address>:3900` and merge that. Every database then also
   archives there.
5. [Recover the databases](#recover-the-databases-from-garage).
6. **Once the NAS is back**, [rebuild it](#rebuild-the-nas) up to step 7, but
   fill `Apps/garage` from this machine instead of from B2: this copy is newer.
    1. Stop Garage here with `docker stop garage-restore`, and on the NAS with
       `docker stop garage` if it already runs there. Copying a running Garage's
       database, or over it, can corrupt it.
    2. Empty `meta/` and `data/` in `/mnt/tank/Apps/garage`, so the two copies
       don't mix, and copy yours into them. Then run
       `sudo chown -R 568:568 /mnt/tank/Apps/garage` on the NAS.
    3. Start Garage on the NAS (rebuild step 6, or `docker start garage` if you
       stopped it) and check it (step 7).
    4. Change `endpointURL` back, then do rebuild steps 9 and 10. Keep
       `~/garage-restore` until the base backups succeed.

## Recover the databases from Garage

A `Cluster` restores itself from Garage when it is created
([Bootstrap](../../infrastructure/storage/postgres.md#bootstrap)). One that was
created while Garage was away is stuck on that, so let Flux create it again.
**Only for a database that is lost:** this deletes its volumes.

```bash
kubectl -n <namespace> get objectstore <app>-postgres-backup -o jsonpath='{.spec.configuration.endpointURL}{"\n"}'
kubectl -n <namespace> delete clusters.postgresql.cnpg.io <app>-postgres
flux -n <namespace> reconcile kustomization <app>
kubectl -n <namespace> get clusters.postgresql.cnpg.io <app>-postgres -w
```

Then restart the app and take a base backup.

## Restore a database from a dump

1. Load the B2 key as [above](#garage-on-another-machine), but with the
   password and bucket of the dumps:

    ```bash
    export RESTIC_PASSWORD="$(op read 'op://homelab/BackBlaze B2/Backup Database/password')"
    export RESTIC_REPOSITORY=b2:vwn-io-truenas-backup-database
    ```

2. Restore the app's dumps. `last/<app>-latest.dump` is a link to the newest:

    ```bash
    mise exec restic -- restic --no-lock restore latest:/<app>/last --target ~/dumps/<app>
    ```

3. **Give the app an empty database.** Its `Cluster` can't start from Garage,
   so label the app's Flux Kustomization `components.postgres/cnpg: init` in
   its `ks.yaml` and merge that. Then delete the stuck `Cluster` as
   [above](#recover-the-databases-from-garage).
4. Load the dump, and restart the app:

    ```bash
    just k8s database restore <namespace> <app> ~/dumps/<app>/<app>-latest.dump
    ```

5. **Once Garage is back**, take a base backup and remove the label. Left in
   place, it turns the next rebuild into an empty database.

## Common mistakes

- **Deleting a database that still runs**, to "restore" it. Its data is on the
  nodes, and newer than any backup.
- **Turning a B2 task on before its dataset is restored.** See step 3 of
  [Rebuild the NAS](#rebuild-the-nas).
- **Disconnecting the old pool with _Delete saved configurations_ on.** It
  deletes the shares and tasks the configuration just brought back.
- **Starting Garage on an empty folder.** It starts without an error, as a new
  node with no buckets and no keys, and every backup fails with an access
  error.
- **Skipping the base backups afterwards.** Everything looks healthy, but a
  restore stops at the gap in the WAL.
