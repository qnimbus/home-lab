---
description: 'Kopiur backups fail with PermissionDenied on /var/cache/kopia after a mover UID change'
---

# KB-006 :: Kopiur backups fail after a mover UID change

From [bykaj's KB-008](https://docs.bykaj.com/operations/troubleshooting/kb/008-kopiur-mover-uid-change/), adapted to this repository. Not seen in this cluster yet.

## Symptom

After `KOPIUR_MOVER_UID` or `KOPIUR_MOVER_GID` changes in an app's `ks.yaml`,
its backups fail with `PermissionDenied` on `/var/cache/kopia`.

## Cause

The mover's cache, the PVC `kopiur-cache-<app>` on `openebs-hostpath`, is
still owned by the old UID.

## Fix

Once the change is merged, delete the cache. It holds only a disposable cache,
and kopiur recreates it on the next run:

```sh
kubectl -n <namespace> delete pvc kopiur-cache-<app>
```

Test with a manual snapshot:

```yaml
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Snapshot
metadata:
  name: <app>-manual
  namespace: <namespace>
spec:
  policyRef:
    name: <app>
```

## Prevention

Delete the cache PVC in the same change that moves the mover's UID.
