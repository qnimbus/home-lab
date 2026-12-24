---
description: Give an app its own Postgres or Dragonfly, the first time without a backup to restore from
---

# New Database

Give an app a database of its own: a CNPG Postgres cluster from the
`database/postgres` component, or a Dragonfly (Redis-compatible) from
`database/dragonfly`. Every app gets its own; there is no shared server. The
details are on [PostgreSQL](../../infrastructure/storage/postgres.md) and in
the [Dragonfly component's README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/database/dragonfly/README.md).

## Postgres

1. **Add the component** to the app's `ks.yaml`, with the `init` label, the
   health checks and `APP`, as in
   [Usage](../../infrastructure/storage/postgres.md#usage). The label makes
   the new cluster start empty: without it, it looks for a backup on Garage
   and fails with `no target backup found`.
2. **Give the HelmRelease a `spec.dependsOn`**, empty (`dependsOn: []`) if it
   depends on nothing. The component appends to it, and fails without it.
3. **Point the app at the database** with the keys of the
   `<app>-postgres-app` Secret (`host`, `port`, `dbname`, `username`,
   `password`) and the host `<app>-postgres-rw`. The
   [Variables](../../infrastructure/storage/postgres.md#variables) set the
   database name, its size and the backup schedule.
4. **Validate and merge**, as in [Adding an app](adding-an-app.md).
5. **Take the first base backup** once the cluster is ready.
   `PostgresBaseBackupMissed` fires until one exists:

    ```bash
    just k8s db-backup <namespace> <app>
    ```

6. **Remove the `init` label** in a second pull request. Left in place, it
   turns the next rebuild of the cluster into an empty database instead of a
   restore.

## Dragonfly

1. **Add the component** to the app's `ks.yaml` with `APP`. For a password,
   add `database/dragonfly/authentication` too, and set
   `DRAGONFLY_PASSWORD_SECRET` to a Secret with a `password` key.
2. **Give the HelmRelease a `spec.dependsOn`**, as for Postgres.
3. **Point the app at `<app>-dragonfly:6379`**.
4. **Add a health check** for the `Dragonfly` (`status.phase == 'Ready'`) when
   the app can't start without it, as
   [`paperless`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/paperless/ks.yaml)
   does.

A Dragonfly keeps its data in memory only, with no volume and no backup, so
a restart empties it: use it for queues and caches, not for data that must be
kept.

## Common mistakes

- **Leaving out the `init` label** on a new Postgres database: the `Cluster`
  never starts.
- **Keeping the `init` label** after the first backup.
- **A HelmRelease without `spec.dependsOn`**: the Kustomization fails to
  build.
- **`healthCheckExprs` without `healthChecks`**: Flux skips the `Cluster`
  check without a word.
- **Starting over by deleting the `Cluster`**: Flux recreates it from the
  backup. Use `just k8s db-reset` (see
  [Starting over](../../infrastructure/storage/postgres.md#starting-over-with-an-empty-database)).
- **A Lua script on Dragonfly** that uses undeclared keys: see
  [KB-016](../troubleshooting/kb/016-dragonfly-undeclared-keys.md).
