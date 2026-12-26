---
description: The reusable kustomize components that apps pull in from their ks.yaml
---

# Components

!!! note "Placeholder"

    Each component's README is the reference until it moves here. The
    [Applications](applications.md) tables show which app uses which.

| Component | Documentation |
| --- | --- |
| `alerts` | [`components/alerts`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/alerts/README.md) |
| `cluster-settings` | [`components/cluster-settings`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/cluster-settings/README.md) |
| `dragonfly` | [below](#dragonfly) |
| `gateway-oidc` | [below](#gateway-oidc) |
| `gpu` | [`components/gpu`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/gpu/README.md) |
| `keda` | [`components/keda`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/keda/README.md) |
| `kopiur` | [Backups → Kopiur](../../infrastructure/storage/backups.md#kopiur) |
| `nfs` | [Storage → The nfs component](../../infrastructure/storage/index.md#the-nfs-component) |
| `postgres` | [PostgreSQL](../../infrastructure/storage/postgres.md) |

## dragonfly

Gives an app its own Dragonfly, a Redis-compatible cache, run by the operator
in [`database`](../../infrastructure/storage/postgres.md#the-database-namespace).

The component adds:

- **`Dragonfly` `${APP}-dragonfly`:** one replica, at
  `${APP}-dragonfly.<namespace>.svc:6379`.
- **`PodMonitor` `${APP}-dragonfly`:** scrapes its metrics on port 9999.
- **A `dependsOn` on the app's HelmRelease**, for `dragonfly-operator` in
  `database`.

In the app's `ks.yaml`:

```yaml
spec:
  components:
    - ../../../../components/database/dragonfly
  postBuild:
    substitute:
      APP: *app
```

For a password, also add
`../../../../components/database/dragonfly/authentication`.

| Variable | Required | Purpose |
| --- | --- | --- |
| `APP` | yes | Names the instance and its PodMonitor |
| `DRAGONFLY_PASSWORD_SECRET` | with `authentication` | Secret whose `password` key is the password |

- **Nothing is persisted.** A restarted pod starts empty.
- **The HelmRelease needs a `spec.dependsOn`**, even an empty one
  (`dependsOn: []`). The component appends to it and fails without it.
- **Add a health check** for the `Dragonfly` (`status.phase == 'Ready'`) when
  the app can't start without it, as
  [paperless](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/paperless/ks.yaml)
  does.
- **The component ships no network policy.** An ingress policy on the instance
  must admit everything that connects: the app, the operator and Prometheus.
  A rule for only one of them, such as metrics, cuts off the others.
- **Instances in one namespace must spread evenly over the nodes.** A pod that
  can't stays `Pending`.
- **Version checks are off** (`--version_check=false`), so Dragonfly sends no
  daily usage report to `version.dragonflydb.io`.

## gateway-oidc

Puts a Pocket ID login in front of a web UI that has no login of its own,
through Envoy Gateway's OIDC support: the app needs no change. When an app
gets it, and what it doesn't cover, is set by this repository's
[Gateway login convention](../../reference/conventions/gateway-login.md).

The component adds:

- **`SecurityPolicy` `${APP}`:** runs the OIDC flow on every request to the
  HTTPRoute `${APP}`.
- **`ExternalSecret` `${APP}-oidc`:** creates the Secret `${APP}-oidc`
  (`client-id`, `client-secret`) from `OIDC_CLIENT_ID` and
  `OIDC_CLIENT_SECRET` in the 1Password item `${APP}`.

| Variable | Required | Default | Purpose |
| --- | --- | --- | --- |
| `APP` | yes | — | Names the route, the 1Password item, and the policy and Secret |

Find what uses it with
`grep -rl components/gateway-oidc kubernetes/apps --include=ks.yaml`.

- **Create the Pocket ID client before merging**, or the route answers with
  an error instead of the app: see
  [Gateway login](../../reference/conventions/gateway-login.md#before-merging).
- **Signing out** at `/oauth2/logout` clears the gateway's session cookies for that
  host. The Pocket ID session stays signed in, so the next visit gets in
  without a prompt.
- **The login only protects the route.** A pod in the cluster can still call
  the app's Service directly, without signing in. So each app on this
  component also needs an ingress policy that limits which pods may connect:
  see [what the login doesn't cover](../../reference/conventions/gateway-login.md#what-it-doesnt-cover).
