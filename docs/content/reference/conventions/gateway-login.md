---
paths:
  - "**/httproute.yaml"
  - "**/securitypolicy.yaml"
  - "kubernetes/components/gateway-oidc/**"
---

# Gateway Login

How a web UI without a login of its own signs in through Pocket ID: an
Envoy Gateway `SecurityPolicy` on its route runs the OIDC flow, so the app
needs no change.

## When

- **The app has no login of its own: add the gateway login.** Do this on
  `envoy-internal` as well as `envoy-external`, because being on the LAN or
  the tailnet doesn't identify anyone.
    - If the app's chart offers single sign-on through `oauth2-proxy` or
      external auth (kguardian's `frontend.sso`), leave that off. Envoy
      Gateway handles OIDC itself, so there's no extra proxy to run.
- **The app supports OIDC: connect it to Pocket ID, and don't add the gateway
  login** (`paperless`, LiteLLM's Admin UI). The app then knows who signed
  in, so it can assign roles and keep an audit trail. The gateway can only let
  someone in or keep them out.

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

- **It protects the whole HTTPRoute `${APP}`**, with the client ID and secret
  from the 1Password item `${APP}`.
- **Don't write the policy by hand.** If an app's route or item doesn't fit
  those names, rename the route or item, or give the component a variable.
  Don't copy it.
- **Leave the other `oidc` fields at Envoy's defaults.** Besides the provider
  and client, the component sets only the logout path, to `/oauth2/logout`:
  the default `/logout` would hide an app's own `/logout` behind the gateway.
  The callback stays `https://<host>/oauth2/callback` on the route's own
  hostname, and the scope `openid`.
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

- `<app>-ingress`, in the app's `ciliumnetworkpolicy.yaml`, on the pod behind
  the route.
- It admits the gateway's pods, the kubelet's probes (`fromEntities: [host]`)
  and the apps that call it, and nothing else. `sabnzbd-ingress` admits Sonarr,
  Radarr and Lidarr this way (see [network policies](../../infrastructure/networking/network-policies.md)).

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
