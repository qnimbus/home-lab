---
description: A dedicated CloudNative-PG cluster per app, its backups, and the database operators behind it
---

# PostgreSQL

There is no shared database server. The [`postgres`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/postgres) component gives each app its own CloudNative-PG `Cluster`, and the operators behind it are in the [`database`](#the-database-namespace) namespace. A Redis-compatible cache comes from the [`dragonfly`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/dragonfly/README.md) component instead. The [New database](../../operations/runbooks/new-database.md) runbook will have the steps for a new one.

Each `Cluster` is backed up to Backblaze B2, or to Garage on the NAS with the `garage` sub-component ([Backups](#backups)), and dumped nightly to the NAS. Every app database in the cluster comes from this component:

```sh
grep -rl components/postgres kubernetes/apps --include=ks.yaml
```

## What it creates

| Resource          | Name                           | Purpose                                                                           |
| ----------------- | ------------------------------ | --------------------------------------------------------------------------------- |
| `Cluster`         | `${APP}-postgres`              | The database, on node-local `openebs-hostpath` storage                            |
| `ObjectStore`     | `${APP}-postgres-backup`       | Barman Cloud S3 target for base backups and WAL archiving                         |
| `ScheduledBackup` | `${APP}-postgres`              | Base backup on `POSTGRES_BACKUP_SCHEDULE`                                         |
| `ExternalSecret`  | `${APP}-postgres`              | S3 credentials from the `cloudnative-pg` 1Password item                           |
| `HelmRelease`     | `${APP}-postgres-backup-local` | CronJob that `pg_dump`s the database to the NAS ([backup-local](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/postgres/backup-local)) |
| `PrometheusRule`  | `${APP}-postgres-backup-local` | `PostgresDumpMissed`: no successful dump in 25 hours                              |
| `PodMonitor`      | `${APP}-postgres-metrics`      | Scrapes each instance's `metrics` port                                            |
| _(patch)_         | every `HelmRelease`            | Appends `dependsOn: database/cloudnative-pg`, so the app waits for the operator   |

## Usage

In the app's `ks.yaml`:

```yaml
metadata:
  name: &app myapp
  labels:
    components.postgres/cnpg: init # only for a brand-new database, see below
spec:
  components:
    - ../../../../components/postgres
  healthCheckExprs:
    - apiVersion: postgresql.cnpg.io/v1
      kind: Cluster
      current: status.conditions.filter(e, e.type == 'Ready').all(e, e.status == 'True')
      failed: status.conditions.filter(e, e.type == 'Ready').all(e, e.status == 'False')
  healthChecks:
    - apiVersion: helm.toolkit.fluxcd.io/v2
      kind: HelmRelease
      name: *app
      namespace: <namespace>
  postBuild:
    substitute:
      APP: *app
```

- **The HelmRelease must already have `spec.dependsOn`**, even if empty (`dependsOn: []`). The component's patch appends to that list and fails if it's missing.
- `healthCheckExprs` does nothing on its own: Flux only evaluates it when the Kustomization also has `healthChecks` (or `wait: true`, which would ignore `healthChecks`). Without the HelmRelease check, the Cluster check is silently skipped.

The app reads its connection from the CNPG-generated `${APP}-postgres-app` Secret (keys `host`, `port`, `dbname`, `username`, `password`, `uri`, `jdbc-uri`, `pgpass`) and connects to `${APP}-postgres-rw`. Prefer the individual keys; most charts don't take `uri`. Worked examples: [`forgejo/app/helmrelease.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/forgejo/app/helmrelease.yaml) (`additionalConfigFromEnvs`) and [`n8n/app/helmrelease.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/automation/n8n/app/helmrelease.yaml) (`env`). There's no `Pooler`/PgBouncer; add one per cluster if transaction pooling is ever needed.

## Variables

| Variable                     | Required | Default        | Purpose                                                                        |
| ---------------------------- | -------- | -------------- | ------------------------------------------------------------------------------ |
| `APP`                        | yes      | —              | Prefix for every resource name and the S3 backup path                          |
| `POSTGRES_DATABASE`          | no       | `${APP}`       | Database created on bootstrap                                                  |
| `POSTGRES_USERNAME`          | no       | `${APP}`       | Owner role created on bootstrap                                                |
| `POSTGRES_INSTANCES`         | no       | `3`            | Pod count; CNPG scales live, no rebuild                                        |
| `POSTGRES_SYNC_REPLICAS`     | no       | `1`            | `postgresql.synchronous.number`; must be lower than `POSTGRES_INSTANCES`       |
| `POSTGRES_DATA_DURABILITY`   | no       | `preferred`    | `postgresql.synchronous.dataDurability`; see [Data durability](#data-durability) |
| `POSTGRES_ENABLE_PDB`        | no       | `true`         | CNPG PodDisruptionBudgets                                                      |
| `POSTGRES_STORAGE`           | no       | `5Gi`          | Per-instance PVC size                                                          |
| `POSTGRES_BACKUP_SCHEDULE`   | no       | `0 40 4 * * *` | Base-backup cron. **Six fields, seconds first**: `0 40 4 * * *` is 04:40 daily |
| `POSTGRES_BACKUP_RETENTION`  | no       | `14d`          | Barman recovery window on S3; see [Backups](#backups)                          |
| `POSTGRES_DUMP_SCHEDULE`     | no       | `0 2 * * *`    | NAS dump cron: a normal five-field Kubernetes CronJob, in UTC                  |
| `POSTGRES_DUMP_MEMORY_LIMIT` | no       | `512Mi`        | NAS dump container's memory limit; see [NAS dumps](#nas-dumps)                 |

Every app gets three instances with one synchronous standby by default: HA everywhere, for three times the pods and storage per app. An app that doesn't need it gets one instance from the `single-instance` sub-component, listed after the component itself:

```yaml
spec:
  components:
    - ../../../../components/postgres
    - ../../../../components/postgres/single-instance
```

It patches the `Cluster` to `instances: 1` and `enablePDB: false`, and removes `postgresql.synchronous`. Variables alone can't do that:

- **A single instance can't have a `synchronous` block at all.** The CRD wants `number` above 0, and the webhook wants it below `instances`, so `1` is the only valid value and it is rejected with one instance. Substitution can't remove a block, hence the sub-component.
- **`POSTGRES_ENABLE_PDB: "true"` with a single instance makes the node undrainable.** CNPG's primary PDB (`minAvailable: 1`) then allows zero evictions, and tuppr's Talos upgrades retry the drain in a loop, bouncing everything else on the node.

| Instances                       | PDB     | During a node drain                                            |
| ------------------------------- | ------- | -------------------------------------------------------------- |
| `3` (default)                   | `true`  | CNPG switches over to a replica; database stays up             |
| `1` (`single-instance`)         | `false` | Database down until its node is back (~10–20 min for Talos)    |

A single instance can't move to another node during a drain: `openebs-hostpath` is node-local, so the recreated pod waits for its node to return.

`mail-archiver`, `firefly` and `paperless` run on one instance. The app tables don't show it: they list them all as `postgres`.

The PodMonitor is the component's own, not the operator's: CNPG deprecates `spec.monitoring.enablePodMonitor`, and says to leave it `false` and create the PodMonitor yourself. It's named `${APP}-postgres-metrics` rather than the operator's `${APP}-postgres`, because the operator's PodMonitor is owned by the `Cluster`, and taking it over under the same name could have the operator delete it. Its name is the `job` label on every `cnpg_*` series.

The PostgreSQL image is the same for every consumer and written as a plain `repo:tag@digest`, so Renovate's `cnpg` preset tracks it natively. Don't wrap it in `${VAR:=…}`: the preset would read that prefix as part of the image name.

### Data durability

Each write waits until one standby has it (`POSTGRES_SYNC_REPLICAS`), so a failover loses nothing. `POSTGRES_DATA_DURABILITY` only decides what happens when **no** standby is healthy, which takes both of a Cluster's standby nodes being down at once:

| `POSTGRES_DATA_DURABILITY` | With no healthy standby                                                                                                       |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| `preferred` (default)      | The primary stops waiting and writes go on, on one node only. Lost only if that node's disk then goes too: back to the last WAL archive (`archive_timeout: 5min`) |
| `required`                 | Every write **hangs**, without an error or a timeout, until a standby is back. Connections pile up toward `max_connections` and the app's health checks fail |

- **Keep `preferred`.** Two nodes down at once is the likelier failure here (a drain overlapping a fault, a node slow to come back after a Talos upgrade), and under `required` it stalls the app. Losing a few minutes of writes on top of that takes a third failure, and the B2 WAL archive and the NAS dumps bound it.
- **`required` is for an app that would rather stop than lose a write it has confirmed.** No app sets it today.
- **Maintenance may block writes under `required` too**: a restore from B2 or an offline major upgrade brings the replicas up after the primary, so writes may wait for the first one to copy the database.
- **The `single-instance` sub-component ignores it**: it removes the `synchronous` block, so there is nothing to wait for.

## Bootstrap

By default the `Cluster` bootstraps with `recovery` from its own `ObjectStore` (Barman server name `${APP}`): `s3://vwn-io-cluster-cnpg/dedicated/${APP}/` on B2, or `s3://cnpg/${APP}/` on Garage for an app with the `garage` sub-component ([Backups](#backups)). Deleting the `Cluster` and its PVCs therefore rebuilds the database from the latest base backup plus WAL. The `cnpg.io/skipEmptyWalArchiveCheck` annotation lets the rebuilt cluster archive to the same path, on a new timeline.

A **brand-new database** has nothing to recover from, and `recovery` fails with "no target backup found". Label the app's Flux Kustomization `components.postgres/cnpg: init`. A patch in [`clusters/main/apps.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/clusters/main/apps.yaml) (see [GitOps](../architecture/gitops.md#cluster-wide-defaults)) then swaps `bootstrap` for a plain `initdb` of `POSTGRES_DATABASE` owned by `POSTGRES_USERNAME`.

**Remove the label once the first backup exists.** It's harmless day to day (bootstrap only runs when the cluster is created), but left in place it turns a future rebuild into an empty `initdb` instead of a restore. To get a backup right away, run `just k8s db-backup <namespace> <app>`.

## Starting over with an empty database

To throw an app's data away and start empty, run `just k8s db-reset <namespace> <app>` ([Just recipes](../../reference/just-recipes.md)). Deleting the `Cluster` by hand isn't enough: Flux recreates it from Git, whose `recovery` bootstrap restores the same data from S3. The `init` label doesn't help here either, because `cluster-apps` reads it from Git while building the Kustomizations, never from the live object.

The recipe suspends the app's Flux Kustomization and HelmReleases, scales their Deployments and StatefulSets to 0 and suspends their CronJobs, then deletes the `Cluster` (its PVCs and the `${APP}-postgres-app` Secret go with it). It creates the same `Cluster` with `initdb`, takes a base backup, and puts everything back as it was. Flux re-applies `bootstrap: recovery` on resume, which CNPG accepts and ignores, since it reads `bootstrap` only when a cluster is created.

- **The app has to create its own schema on start**, as most do. One that expects a restored database won't come up.
- **A DaemonSet keeps running.** It can't be scaled to 0; it has to tolerate the database disappearing for a few minutes.
- **The old backups stay** until `POSTGRES_BACKUP_RETENTION` and the NAS dump retention remove them. The new base backup is newer, so a rebuild from S3 restores the empty database.
- **If it stops part-way**, it logs the replica counts it saved and the `flux resume` commands, and leaves Flux suspended. Resuming before the new `Cluster` exists recreates the old one from S3.

## Renaming an app

Every name, including the S3 path, derives from `${APP}`, so a rename creates a new, empty cluster and the data moves by dump and restore:

1. Dump the old database: `just k8s database dump <ns> <old> "" <db>`.
2. In the new `ks.yaml`, add the `init` label. If the app uses kopiur, pin `KOPIUR_CLAIM` to the old claim name: its snapshots are keyed on it, and a new name restores an empty volume.
3. **Right before pushing**, `kubectl -n <ns> patch ks <old> --type merge -p '{"spec":{"deletionPolicy":"Orphan"}}'`. Otherwise pruning the old Kustomization deletes the old cluster and PVCs. Push nothing else first: a `cluster-apps` reconcile resets it.
4. Once the rename is applied, delete the old HelmRelease **and its HTTPRoute/InterceptorRoute**. The older route wins a hostname conflict and sends traffic to the deleted Service. Delete the old ExternalSecret too if the new one targets the same Secret name: ESO won't take over a Secret another ExternalSecret owns.
5. `just k8s database restore <ns> <new> <file> <db>` (its prompt needs a real terminal), restart the app, take a backup, then drop the label.
6. Delete the orphans by hand, the old `Cluster` last. Keep anything named after a pinned `KOPIUR_CLAIM`. Everything the old Kustomization applied, the components' objects included, still carries its label, so this lists them all:

    ```bash
    kubectl get "$(kubectl api-resources --verbs=list --namespaced -o name | grep -v '^events' | paste -sd, -)" \
      -n <ns> -l kustomize.toolkit.fluxcd.io/name=<old> -o name
    ```

    A hand-written list of kinds misses whatever a component adds, such as `components/dragonfly`'s PodMonitor. Objects an operator created carry no Flux label and go with their owner.

7. To drop the `KOPIUR_CLAIM` pin later, first check what the claim holds. An empty claim, or one with only derived data, can switch straight away, because the new claim starts empty. Real data has to be copied across first. The old claim isn't pruned (it's create-once), so delete it by hand. Its kopia snapshots and policies stay in the repository, because deleting a schedule defaults to `onScheduleDelete: Retain`. Delete them in the Kopia UI (`kopia.${DOMAIN_CLUSTER}`, see [Backups](backups.md#the-kopia-ui)), or with the CLI from `nas-kopia-ui`'s pod:

    ```bash
    kubectl -n system exec deploy/nas-kopia-ui -- kopia snapshot delete --all-snapshots-for-source <claim>@<ns>:/pvc/<claim> --delete
    kubectl -n system exec deploy/nas-kopia-ui -- kopia policy delete <claim>@<ns>:/pvc/<claim> <claim>@<ns>
    ```

    `<claim>` is the old pinned claim name, which is also the policy name kopia files it under: `<old>-config`, not `<old>`, if that was the claim's name. The space comes back after the next full maintenance run and kopia's safety delay.

## Backups

Base backups on the schedule above, plus continuous WAL archiving, are zstd-compressed and kept for `POSTGRES_BACKUP_RETENTION` (14 days by default). They are moving, one app at a time, from Backblaze B2 to [Garage](../../platforms/docker/index.md#03-garage) on the NAS, which the NAS copies to B2 every 6 hours ([off-site backups](nas.md#off-site-backups)):

| Apps | Destination | Encryption |
| --- | --- | --- |
| `firefly`, `forgejo`, `litellm`, `n8n`, `paperless` | Garage, `s3://cnpg/${APP}/` at `http://${NAS_HOST}:3900` | None: Garage ignores `AES256` |
| The others | B2, `s3://vwn-io-cluster-cnpg/dedicated/${APP}/` | `AES256` |

An app moves with the `garage` sub-component, listed after the component itself:

```yaml
spec:
  components:
    - ../../../../components/postgres
    - ../../../../components/postgres/garage
```

It patches the `ObjectStore` (endpoint, bucket, no `encryption`, and the region `garage`) and the `${APP}-postgres` ExternalSecret, which then reads `GARAGE_ACCESS_KEY` and `GARAGE_SECRET_KEY` from the same `cloudnative-pg` item. That key may use only the `cnpg` bucket. Once every app has moved, the sub-component goes into the component itself.

- **Garage needs the region.** It refuses a request signed for any region but `garage` (its `s3_region`), and Barman signs for `us-east-1` unless told otherwise.
- **Take a base backup right after moving an app**: `just k8s db-backup <namespace> <app>`. Until there is one in Garage, a recreated cluster can't restore, because its bootstrap reads the same `ObjectStore`. The old backups stay in B2, where nothing applies the retention to them any more. Take it only once the `ObjectStore` shows Garage (`kubectl -n <namespace> get objectstore <app>-postgres-backup -o jsonpath='{.spec.configuration.endpointURL}'`): a backup taken before Flux has applied the change still goes to B2, and the `Backup` doesn't say where it went. The plugin's log on the instance that took it does (`--endpoint-url`), and that is usually a standby.
- **The sub-component's ExternalSecret target is `\$\{APP\}-postgres`, escaped:** kustomize reads a target name as a regular expression, so `${APP}` matches nothing, and without a name the patch would also hit the app's own ExternalSecrets.

**Every base backup is a full copy of the database**, so the bucket holds roughly one copy per scheduled run inside the window, plus the WAL. For a large database, back up less often rather than shortening the window alone: WAL still allows a restore to any point in the window, and the retention keeps the last base backup before it, so a weekly schedule with `7d` keeps two copies. `mail-archiver`, whose attachments make it the largest, does that.

- **Keep the `AWS_*_CHECKSUM_*: when_required` env on the `ObjectStore` sidecar.** Newer botocore sends chunked-trailer checksums without `Content-Length`, which B2 rejects with `MissingContentLength`.
- The superuser needs no 1Password wiring: `enableSuperuserAccess` without a `superuserSecret` makes CNPG generate one per cluster, and the NAS dump logs in with it.

### NAS dumps

A second, independent copy: the `${APP}-postgres-backup-local` CronJob ([postgres-backup-local](https://github.com/prodrigestivill/docker-postgres-backup-local), retention in [its HelmRelease](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/backup-local/helmrelease.yaml)) writes a `pg_dump` custom-format file to `/mnt/tank/Backup/Database/${APP}/` on the NAS, as `kubernetes` 3001:3001. Unlike the Barman backups, a dump survives losing the B2 bucket or its credentials, and restores into a newer PostgreSQL major. `just k8s database restore <namespace> <app> <file>` takes it directly; `kubectl create job -n <namespace> --from=cronjob/<app>-postgres-backup-local <app>-dump-test` runs one by hand.

**Keep the dump image's major tag equal to the `cnpg` image's PostgreSQL major.** `pg_dump` can't dump a newer server. The job creates `/backups/${APP}` itself before calling `/backup.sh`, because the image checks that `BACKUP_DIR` exists before its own `mkdir` runs, so a first run would otherwise always fail. The same wrapper sets `umask 0027`, because the image has no setting for modes. On the NAS the [dataset's inherited ACL](nas.md#acls-per-dataset) decides instead: `kubernetes` has full access, its group can read, and nobody else gets in.

**The dump's memory is mostly page cache, not `pg_dump`.** Writing the dump file over NFS fills the pod's page cache faster than the NAS takes it, and that cache counts against the container's memory limit. A large database then gets OOMKilled with `pg_dump` itself at a few dozen MB, and Prometheus' 30-second samples miss the peak. Raise `POSTGRES_DUMP_MEMORY_LIMIT` for that app (`mail-archiver` sets `1Gi`) rather than lowering it to what the graphs show.

## Caveats

- **No alerting on the S3 backups.** The NAS dumps are covered: `PostgresDumpMissed` fires after 25 hours without a success, and a failed run trips the stock `KubeJobFailed`. For S3, a rule has to watch the Barman plugin's `barman_cloud_cloudnative_pg_io_last_{available,failed}_backup_timestamp`. `cnpg_collector_last_available_backup_timestamp` and the `Cluster.status` backup fields stay at zero for plugin-based backups ([plugin-barman-cloud#380](https://github.com/cloudnative-pg/plugin-barman-cloud/issues/380)). A `PrometheusRule` in this component, keyed on `${APP}-postgres`, would cover every consumer.
- **`stopDelay: 180` and `smartShutdownTimeout: 60` keep a stopping instance inside a node drain.** CNPG gives a pod `stopDelay` as its termination grace period, 1800 seconds by default, while a Talos upgrade gives up on a drain after 5 minutes. The instance manager sometimes hangs after Postgres has stopped, and with the default it would fail tuppr's upgrade and leave the node cordoned ([KB-013](../../operations/troubleshooting/kb/013-talos-drain-cnpg-shutdown-hang.md)). The smart phase gets a minute for clients to disconnect, then the fast shutdown the rest. `stopDelay` has to stay above `smartShutdownTimeout`, or CNPG skips the smart phase. Changing `stopDelay` changes the pods' grace period, which restarts every instance, with a switchover of each primary.

## The database namespace

The database operators, and pgAdmin to look inside the databases. Nothing in [`kubernetes/apps/database`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database) is a database: each app gets its own instance, in its own namespace, by pulling in a component, `postgres` for a CloudNative-PG `Cluster` with its backups, [`dragonfly`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/dragonfly/README.md) for a Redis-compatible `Dragonfly`.

### Apps

| App                       | What it does                                                      | Notes                                                                    |
| ------------------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------ |
| `cloudnative-pg-operator` | The CloudNative-PG operator, its dashboard and alert rules        | The HelmRelease is `cloudnative-pg`                                      |
| `plugin-barman-cloud`     | CNPG plugin that ships base backups and WAL to S3 (`ObjectStore`) | Needs cert-manager, which bootstrap installs; waits for the operator at runtime |
| `dragonfly-operator`      | The Dragonfly operator and its dashboard                          | Lives in [dragonfly/](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/dragonfly); the HelmRelease has the same name   |
| [`pgadmin`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/pgadmin)    | pgAdmin, a web UI for every CNPG `Cluster`                        | `pgadmin.${DOMAIN_CLUSTER}`; signs in through Pocket ID; scales to zero (KEDA HTTP) |

The first two share [cloudnative-pg/ks.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/database/cloudnative-pg/ks.yaml).

### How it fits together

- **Apps wait for an operator through their HelmRelease, not their Kustomization.** Each component patches `dependsOn` onto the app's HelmRelease: `cloudnative-pg` or `dragonfly-operator`, in `database`. Renaming one of these HelmReleases therefore breaks every consumer; find them with `grep -rl "components/postgres\|components/dragonfly" kubernetes/apps --include=ks.yaml`.
- **`plugin-barman-cloud` talks to the operator over mutual TLS.** Its chart creates a self-signed `Issuer` and two `Certificate`s, so it needs cert-manager's CRDs and webhook, but no `ClusterIssuer`. Its Kustomization has no `dependsOn` on `cert-manager`: bootstrap installs cert-manager before Flux starts, so it is always there.
- **Dashboards reach Grafana two ways.** The CNPG chart only renders a ConfigMap (`monitoring.grafanaDashboard.create`), so [grafanadashboard.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/database/cloudnative-pg/operator/app/grafanadashboard.yaml) wraps it in a `GrafanaDashboard`. The Dragonfly chart renders its own `GrafanaDashboard` (`grafanaDashboard.grafanaOperator`). See [observability](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md) for how Grafana selects them.
- **The alert rules cover every `Cluster` in the cluster**, whichever namespace it is in: [prometheusrule.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/database/cloudnative-pg/operator/app/prometheusrule.yaml) reads the `cnpg_*` metrics the instances export. Backup alerting is the component's business, see [Caveats](#caveats).

### Operating

```bash
kubectl get clusters.postgresql.cnpg.io,dragonflies -A        # every instance and its state
kubectl get backups.postgresql.cnpg.io -A                     # base backups and their phase
just k8s db-backup <namespace> <app>                          # base backup to S3, now
just k8s database dump <namespace> <app> [file] [db]          # pg_dump to a local file
just k8s database restore <namespace> <app> <file> [db]       # DESTRUCTIVE, asks first
```

`dump` and `restore` ([mod.just](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/database/mod.just)) work on the `<app>-postgres` cluster's primary. `restore` drops and recreates the objects in the target database and disconnects its clients first; it needs a real terminal for the confirmation. A relative file path is resolved against the directory `just` was called from.

#### Adding a database to pgAdmin

pgAdmin's server list isn't in Git: servers are added in its UI and kept on its kopiur-backed volume. For an app's cluster, register:

| Field                | Value                                             |
| -------------------- | ------------------------------------------------- |
| Host                 | `<app>-postgres-rw.<namespace>.svc.cluster.local` |
| Port                 | `5432`                                            |
| Maintenance database | `postgres`                                        |
| Username             | `postgres`                                        |
| Password             | the `password` key of `<app>-postgres-superuser`  |

```bash
kubectl -n <namespace> get secret <app>-postgres-superuser -o jsonpath='{.data.password}' | base64 -d
```

That is the superuser the postgres component switches on (`enableSuperuserAccess`). CNPG's default `pg_hba` accepts password logins from any address and no network policy selects the database pods, so nothing has to be opened. The app's own owner role, from `<app>-postgres-app`, works too when superuser rights aren't needed.

### Gotchas

- **Uninstalling an operator must never take its CRDs along.** Deleting a CRD deletes every `Cluster` or `Dragonfly` in the cluster, and with it the data. All three charts template their CRDs with `helm.sh/resource-policy: keep` (for Dragonfly through its default `crds.keep: true`; don't switch that off). Before moving or renaming a release here, read [CRDs installed by Helm releases](../../reference/conventions/helm-crds.md).
- **The operators are not in bootstrap's CRD phase.** On a fresh cluster an app with a `Cluster` or `Dragonfly` fails its dry-run until the operator has installed its CRDs, and Flux retries it.
- **An operator upgrade can restart every database.** A new CNPG operator version rolls out its instance manager to all `Cluster` pods; an app on `single-instance` is briefly down, and the others switch over to a replica.
- **The Barman plugin runs as a sidecar in every `Cluster` pod**, injected by the operator. Its image version follows the plugin's chart, so an upgrade here also changes the database pods.
- **pgAdmin signs in only through Pocket ID** (`AUTHENTICATION_SOURCES: ['oauth2']`), with the OIDC client `pgAdmin`. Only the Pocket ID group `administrators` gets in, checked twice: the client is restricted to it in Pocket ID, and pgAdmin checks the `groups` claim (`OAUTH2_ADDITIONAL_CLAIMS`, which needs the `groups` scope). Renaming the group locks everyone out until both follow. Callback `https://pgadmin.${DOMAIN_CLUSTER}/oauth2/authorize`, PKCE on; its ID and secret are `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the `pgadmin` 1Password item.
    - **It skips its login page** (`OAUTH2_AUTO_LOGIN`). `/login?no_auto_login` shows it.
    - **Logging out also ends the Pocket ID session** (`OAUTH2_LOGOUT_URL`), so `https://pgadmin.${DOMAIN_CLUSTER}/` must be among the client's logout callback URLs.
    - **The first Pocket ID login creates a new pgAdmin user** (`OAUTH2_AUTO_CREATE_USER`), keyed on the email claim. pgAdmin keeps users apart by authentication source, so it doesn't see what the internal user saved.
    - **It asks for a master password** the first time you open it after it starts, which with scale to zero is after every 30 idle minutes. It encrypts the server passwords you save; with a Pocket ID login pgAdmin has no password of yours to use as the key. pgAdmin can't read it from anywhere, so it is kept by hand as `MASTER_PASSWORD` in the `pgadmin` item. Cancelling only means it can't save passwords. Resetting it, from the same prompt, deletes every saved password; the servers stay.
    - **If Pocket ID is down,** add `'internal'` to `AUTHENTICATION_SOURCES` and log in at `/login?no_auto_login` with the `pgadmin` item's `EMAIL` and `PASSWORD`. `PGADMIN_DEFAULT_EMAIL` and `PGADMIN_DEFAULT_PASSWORD` create that internal user when the SQLite database in `/var/lib/pgadmin` is new; changing the item afterwards changes nothing.
- **pgAdmin scales to zero after 30 minutes without requests** ([`keda/http-scaler`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/keda/README.md)). Its HTTPRoute points at the KEDA interceptor in `system`, which needs `database` in its [ReferenceGrant](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/keda/app-http-add-on/referencegrant.yaml); while the pod starts, the `InterceptorRoute` serves a self-refreshing "Starting pgAdmin…" page. Sessions are kept on its volume, so you stay logged in across a restart.
- **A saved server password goes stale when a cluster is rebuilt.** CNPG generates a new `<app>-postgres-superuser` password for every new `Cluster`, a restore from backup included.
- **pgAdmin writes its config to `/tmp`, not `/pgadmin4`.** The entrypoint turns each `PGADMIN_CONFIG_*` variable into a Python line in `config_distro.py`. `PGADMIN_CUSTOM_CONFIG_DISTRO_FILE` moves that file onto the `emptyDir`, so the root filesystem stays read-only. String values carry their own quotes for the same reason: `"'smtp-relay.mail.svc.cluster.local'"`.
