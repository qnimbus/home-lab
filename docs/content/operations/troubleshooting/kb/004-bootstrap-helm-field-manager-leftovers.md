---
description: 'A field a chart no longer renders stays on a release that bootstrap installed'
---

# KB-004 :: Leftover fields on bootstrap-installed releases

From [bykaj's KB-005](https://docs.bykaj.com/operations/troubleshooting/kb/005-bootstrap-helm-field-manager-leftovers/), adapted to this repository. Not seen in this cluster yet.

## Symptom

A chart bump for a release that `just bootstrap` installs (Cilium, CoreDNS,
Spegel, cert-manager, External Secrets, 1Password Connect, Flux) removes a
field, but the field stays on the live object.

## Cause

The bootstrap helmfiles apply these objects with the field manager `helm`.
Once Flux takes over, helm-controller applies them as `helm-controller`. A
field the chart stops rendering is still owned by `helm`, so nothing removes
it.

bykaj hit this when Spegel dropped `service.kubernetes.io/topology-mode: auto`
from its Service: the leftover annotation took precedence over
`trafficDistribution: PreferSameNode`, so image pulls weren't served from the
same node.

## Fix

Look for fields owned by `helm` that the current chart no longer renders:

```sh
kubectl -n <namespace> get <kind> <name> --show-managed-fields -o yaml
```

Remove each one by hand, an annotation for example with:

```sh
kubectl -n <namespace> annotate <kind> <name> <annotation-key>-
```

## Prevention

After a bootstrap release's chart drops a field, check the live object.
