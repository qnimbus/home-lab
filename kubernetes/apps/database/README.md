# database

The database operators (CloudNative-PG with its Barman Cloud plugin, Dragonfly) and pgAdmin. Nothing here is a database: each app gets its own instance from `components/database/postgres` or `components/database/dragonfly`.

Documented on the docs site: [PostgreSQL → The database namespace](https://docs.clustrs.dev/infrastructure/storage/postgres/#the-database-namespace) ([source](../../../docs/content/infrastructure/storage/postgres.md)): how the operators fit together, operating, adding a database to pgAdmin, and gotchas.

```bash
kubectl get clusters.postgresql.cnpg.io,dragonflies -A   # every instance and its state
```
