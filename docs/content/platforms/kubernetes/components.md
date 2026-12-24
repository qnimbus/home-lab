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
| `dragonfly` | [`components/database/dragonfly`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/database/dragonfly/README.md) |
| `gateway-oidc` | [below](#gateway-oidc) |
| `gpu` | [`components/gpu`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/gpu/README.md) |
| `keda` | [`components/keda`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/keda/README.md) |
| `kopiur` | [Backups → Kopiur](../../infrastructure/storage/backups.md#kopiur) |
| `nfs` | [Storage → The nfs component](../../infrastructure/storage/index.md#the-nfs-component) |
| `postgres` | [PostgreSQL](../../infrastructure/storage/postgres.md) |

## gateway-oidc

Puts a Pocket ID login in front of a web UI that has no login of its own,
through Envoy Gateway's OIDC support: the app needs no change. When an app
gets it, and what it doesn't cover, is set by this repository's
[Gateway login convention](../../reference/conventions/gateway-login.md).

| Resource | Name | Purpose |
| --- | --- | --- |
| `SecurityPolicy` | `${APP}` | Runs the OIDC flow on every request to the HTTPRoute `${APP}` |
| `ExternalSecret` | `${APP}-oidc` | The Secret `${APP}-oidc` (`client-id`, `client-secret`), from `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the 1Password item `${APP}` |

| Variable | Required | Default | Purpose |
| --- | --- | --- | --- |
| `APP` | yes | — | Names the route, the 1Password item, and the policy and Secret |

Find what uses it with
`grep -rl components/gateway-oidc kubernetes/apps --include=ks.yaml`.

- **Create the Pocket ID client before merging**: name `${APP}`, callback
  `https://<host>/oauth2/callback`, and the allowed user groups. Put its ID
  and secret in the item. Until both are there the Secret doesn't exist,
  and the route answers with an error instead of the app.
- **Signing out** at `/oauth2/logout` clears the gateway's session cookies for that
  host. The Pocket ID session stays signed in, so the next visit gets in
  without a prompt.
- **Anything that reaches the Service directly skips the login.** So each
  app on the component also gets an `<app>-ingress` policy, written by hand
  in its own `ciliumnetworkpolicy.yaml`: it admits only the gateway, the
  kubelet's probes and the apps that call it (Sonarr and Radarr call
  SABnzbd, for example). See the Gateway login class on
  [Network policies](../../infrastructure/networking/network-policies.md).
