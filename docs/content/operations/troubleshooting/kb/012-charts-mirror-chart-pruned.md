---
description: 'An OCIRepository on charts-mirror fails with DENIED: requested access to the resource is denied'
---

# KB-012 :: Chart pull `DENIED` from the charts mirror

From [bykaj's KB-019](https://docs.bykaj.com/operations/troubleshooting/kb/019-charts-mirror-chart-pruned/), adapted to this repository. Not seen in this cluster yet.

## Symptom

An `OCIRepository` on `ghcr.io/home-operations/charts-mirror` isn't ready,
with:

```text
failed to determine artifact digest: GET https://ghcr.io/token?...: DENIED: requested access to the resource is denied
```

The HelmRelease stays ready on the chart it has, but can't be upgraded.

## Cause

The mirror only republishes charts that have no official OCI release. Once
upstream publishes one, the mirror marks its copy deprecated and deletes it
six months later. ghcr.io then answers `DENIED`, not `NOT_FOUND`. Before
that, the copy just stops getting new versions, and Renovate opens no PR.

## Fix

Find the official OCI location: the mirror's deprecation commit
(`apps/<chart>/metadata.yaml`), or upstream's release workflow. Check that it
has the pinned version under the same chart name:

```sh
helm show chart oci://<registry>/<path>/<chart> --version <tag>
```

Then change only the `url` in the app's `ocirepository.yaml` and keep the
tag. With the same chart name, Flux upgrades in place instead of reinstalling,
and Renovate takes newer versions from the new location.

## Prevention

List the charts still on the mirror and check each for a deprecation:

```sh
grep -rho 'charts-mirror/[a-z0-9-]*' kubernetes | sort -u
```

[Helm chart sources](../../../reference/conventions/helm-sources.md) prefers
upstream's own registry.
