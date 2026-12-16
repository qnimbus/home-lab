# rook-ceph

The cluster's replicated block storage: a Rook-managed Ceph cluster on one dedicated NVMe in each node, serving the default StorageClass `ceph-block` and the `ceph-block-snapshot` VolumeSnapshotClass that kopiur backups use.

Documented on the docs site: [Rook-Ceph](https://docs.clustrs.dev/infrastructure/storage/ceph/) ([source](../../../docs/content/infrastructure/storage/ceph.md)): how the three releases fit together, the upgrade order, operating, and the settings not to change.

```bash
just k8s toolbox                      # shell in rook-ceph-tools: ceph status, ceph osd tree, ceph df
kubectl -n rook-ceph get cephcluster  # health as Flux and tuppr see it
```
