---
paths:
  - "kubernetes/**/ks.yaml"
  - "kubernetes/clusters/**"
description: When a Flux Kustomization gets dependsOn, and the fields it leaves out
---

# Flux Kustomization conventions

For a Flux `Kustomization`'s `spec` (`kubernetes/apps/**/ks.yaml`).

## `dependsOn`: structural ordering only, not runtime readiness

Add `dependsOn` only when the target's _existence_ (a CRD, or an object
another Kustomization creates) is required for this Kustomization's own
dry-run apply to succeed. Not to wait for something to become ready at
runtime.

### Use it for

- **Operator → CRD consumer**: a Kustomization defining a CR
  (`LiteLLMVirtualKey`, `InterceptorRoute`, `Connector`) whose CRD another
  app's Helm chart installs. Not needed when bootstrap already installs
  that CRD, which it does for every chart in
  `bootstrap/kubernetes/helmfile/crds.yaml` (CRDs only) and
  `bootstrap/kubernetes/helmfile/apps.yaml` (the whole chart: Cilium,
  cert-manager, External Secrets, Flux). Check both first.
- **An app's own two-stage split** (`tuppr` → `tuppr-upgrade`): two
  `Kustomization` documents in one `ks.yaml`, the operator (HelmRelease +
  `healthChecks` on it), then the CRD instances (`dependsOn` the
  operator). Flux dry-runs every resource in a Kustomization before
  applying any of them, so the two can never share one.
- **The storage behind a PVC** (accepted exception): `rook-ceph-cluster`
  for `ceph-block`, `csi-driver-nfs` for `nfs`, `csi-driver-smb` for an SMB
  volume (its Kustomization also creates the mount credentials). Runtime
  ordering, kept deliberately: it keeps a fresh bootstrap from piling up
  `Pending` PVCs and timed-out Helm installs while Ceph comes up. The cost:
  a not-Ready storage Kustomization also pauses reconciliation of its
  dependents.
- **Restoring certificates before cert-manager sees them** (accepted
  exception): `network/certificates-export` depends on
  `certificates-import` (`wait: true`). A `Certificate` that finds no
  Secret makes cert-manager issue a new one from Let's Encrypt instead of
  adopting the copy restored from 1Password.
- **LAN-only `DNSEndpoint`s after the Cloudflare exclusion** (accepted
  exception): a Kustomization holding a `DNSEndpoint` for a private address
  (`network/external-services`, `mail/smtp-relay`) depends on
  `external-dns-unifi` (structural: the CRD) and on
  `external-dns-cloudflare`, whose `excludeDomains` is all that keeps the
  record out of public DNS. A commit that adds a zone to the exclusion and
  the first record under it then can't publish the record first. Once
  published it would stay: external-dns no longer sees an excluded zone's
  records to delete them.

### Don't use it for

- Waiting on External Secrets: neither `dependsOn: onepassword-store` for
  the store to sync, nor `dependsOn: external-secrets` for the webhook. The
  operator retries a store on its own, and Flux retries a dry-run that fails
  while the webhook isn't serving. The dry-run itself only needs the
  `ExternalSecret` CRD.
- The database operators, for an app that uses `components/database/postgres` or
  `components/database/dragonfly`. Its `Cluster` or `Dragonfly` does need the
  operator's CRD, but only a fresh bootstrap lacks it, and there Flux
  retries the failed dry-run until the operator is installed. A
  `dependsOn` would be checked on every reconcile instead: an operator
  that isn't Ready would pause every app with a database. The components
  already order the app's HelmRelease after the operator's.
- The other operators behind a component, for the same reason: `keda`
  for a `ScaledObject` (`components/keda/*`) and `kopiur` or
  `kopiur-repository` for `components/kopiur/backup`. Bootstrap installs
  kopiur's CRDs; until its admission webhook serves, Flux retries.
  `keda-add-ons-http` is the exception: its `InterceptorRoute` CRD comes
  only from that chart, so `components/keda/http-scaler` needs the
  `dependsOn`.
- If a dependent genuinely can't tolerate the secret being briefly absent,
  move the `ExternalSecret` into an upstream Kustomization the dependent
  already depends on and gate it there (`wait: true`, or `healthChecks` as
  `grafana-operator` does for `grafana`). Example:
  `rook-ceph-dashboard-password`'s `ExternalSecret` lives in the Rook
  operator's Kustomization, not the CephCluster one that reads it. When no
  such upstream Kustomization exists, skip the dependency entirely.

## `dependsOn[].namespace`: only for another namespace

An entry names its `namespace` only when the target Kustomization is in a
different one. Left out, it defaults to the Kustomization's own namespace,
which the namespace's `kustomization.yaml` stamps on. A same-namespace
entry is just `- name: <target>`. Existing entries that spell it out are
leftovers: fix them when the file is touched.

## `commonMetadata.labels: {app.kubernetes.io/name: *app}`: don't add

It stamps the label onto every resource the Kustomization renders, not just
Pods, and nothing selects on it: no `NetworkPolicy`, `PodDisruptionBudget`,
Flux `Alert`, Grafana dashboard selector or justfile recipe. Leave it out
unless a real selector need shows up.
