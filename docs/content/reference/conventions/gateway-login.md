---
paths:
  - "**/httproute.yaml"
  - "**/securitypolicy.yaml"
  - "kubernetes/components/gateway-oidc/**"
---

# Gateway Login

How a web UI without a login of its own signs in through Pocket ID: an
Envoy Gateway `SecurityPolicy` on its route runs the OIDC flow, so the app
needs no change. The first is `observability/kguardian`.

## When

- **A route to a UI with no login of its own gets one**, on `envoy-internal`
  as well as `envoy-external`: the LAN and the tailnet aren't a login.
- **An app that speaks OIDC itself uses its own login instead** (`paperless`,
  LiteLLM's Admin UI). It then knows who signed in, for roles and audit; the
  gateway can only let a person in or not.
- **Not a chart's `oauth2-proxy` or ext-auth option** (kguardian's
  `frontend.sso`): Envoy Gateway does OIDC itself, with nothing extra to run.

## The component

Pull in [`components/gateway-oidc`](../../platforms/kubernetes/components.md#gateway-oidc)
from the app's `ks.yaml`, with `APP` set:

```yaml
spec:
  components:
    - ../../../../components/gateway-oidc
  postBuild:
    substitute:
      APP: *app
```

- **It protects the HTTPRoute named `${APP}`**, the whole route. It adds
  the `SecurityPolicy` `${APP}` and the ExternalSecret `${APP}-oidc`, which
  reads `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` from the 1Password item
  `${APP}`. Those fields carry no prefix: the template names the Secret's
  keys, so no `rewrite` is needed.
- **Don't write the policy by hand.** An app whose route or item doesn't fit
  the component's names gets its route or item renamed, or the component a
  variable, not a copy.
- **The other `oidc` fields stay at Envoy's defaults.** The callback is
  `https://<host>/oauth2/callback` on the route's own hostname, and the
  scope is `openid`. Only the logout path is set, to `/oauth2/logout`: the
  default `/logout` would hide an app's own `/logout` behind the gateway.
- **Restrict who may sign in in Pocket ID**, with the client's allowed user
  groups, not in the policy. Pocket ID refuses everyone else before a token
  is issued.

## Before merging

Do both steps first. Merged without them, the Secret `<app>-oidc` can't be
created, and the route answers with an error instead of the app.

1. Create the Pocket ID client: name `<app>`, callback
   `https://<host>/oauth2/callback`, and the allowed user groups.
2. Put its ID and secret in the 1Password item `<app>`, as `OIDC_CLIENT_ID`
   and `OIDC_CLIENT_SECRET`.

## What it doesn't cover

**Callers inside the cluster.** A pod that calls the app's Service directly
never meets the policy. So propose an ingress policy with the component, in
the same change:

- `<app>-ingress`, on the pod behind the route.
- It admits the gateway's pods, the kubelet's probes (`fromEntities: [host]`)
  and the apps that call it, and nothing else. `sabnzbd-ingress` admits Sonarr
  and Radarr this way (see [network policies](../../infrastructure/networking/network-policies.md)).

**Tailscale.** A Tailscale ingress (`className: tailscale`, as `seerr` has)
goes around the gateway. Don't give one to an app behind the login.

**Clients that aren't browsers.** An API client, a webhook or a mobile app
gets a redirect to Pocket ID instead of an answer. Put the paths it uses on a
second HTTPRoute, `<app>-api`:

- Give it the same `hostnames` and `parentRefs` as `<app>`, and `matches` for
  those paths only, as
  [Sonarr's `httproute.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/downloads/sonarr/app/httproute.yaml)
  does for `/api` and `/feed`.
- The component leaves this route alone, so **the app has to authenticate
  those paths itself**.
