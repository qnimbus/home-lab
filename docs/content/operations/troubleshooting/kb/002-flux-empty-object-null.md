---
description: 'A Flux dry run fails with `must be of type object: "null"`'
---

# KB-002 Flux applies `{}` as `null`

From [bykaj's KB-001](https://docs.bykaj.com/operations/troubleshooting/kb/001-flux-empty-object-null/), adapted to this repository. Not seen in this cluster yet.

## Symptom

A Flux Kustomization fails its dry run on a field written as `{}`:

```text
spec.<field> in body must be of type object: "null"
```

`kustomize build | kubectl apply --dry-run=server -f -` passes on the same
manifests.

## Cause

Flux turns an empty map (`{}`) into `null` before it applies the object.
kubectl keeps the `{}`, so a plain kubectl dry run doesn't show the problem.
A CRD field typed as an object then rejects the `null`.

## Fix

Give the field at least one key, or leave it out if the CRD allows that. To
test what Flux will send:

```sh
flux build ks <name> --path <path> --kustomization-file <ks.yaml> --dry-run \
  | kubectl apply --server-side --dry-run=server -f -
```

## Prevention

Don't write `{}` for an object-typed field of a custom resource.
