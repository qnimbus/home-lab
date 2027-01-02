# system

Cluster-wide services that apps rely on: storage drivers, backups, snapshots, autoscaling, config reloads, GPU access and the schema site.

Documented on the docs site: [App Notes → system](https://docs.clustrs.dev/platforms/kubernetes/app-notes/#system) ([source](../../../docs/content/platforms/kubernetes/app-notes.md#system)): per-app gotchas. Storage and backups are on [Storage](https://docs.clustrs.dev/infrastructure/storage/).

```bash
kubectl -n system get helmreleases   # every release and its state
```
