# nfs

A dedicated volume on the NAS for an app's small, rebuildable state, through the `nfs` StorageClass (csi-driver-nfs) instead of Ceph. It has no backups, and deleting the PVC deletes its data.

Documented on the docs site: [Storage → The nfs component](https://docs.clustrs.dev/infrastructure/storage/#the-nfs-component) ([source](../../../docs/content/infrastructure/storage/index.md)): when to use it and when not, usage, variables and caveats.
