# Gateway login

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

## The files

Next to the app's `httproute.yaml`:

```yaml
---
# yaml-language-server: $schema=https://schemas.clustrs.dev/gateway.envoyproxy.io/securitypolicy_v1alpha1.json
apiVersion: gateway.envoyproxy.io/v1alpha1
kind: SecurityPolicy
metadata:
  name: <app>
spec:
  oidc:
    clientIDRef:
      name: <app>-oidc
    clientSecret:
      name: <app>-oidc
    provider:
      issuer: https://${DOMAIN_ID}
  targetRefs:
    - group: gateway.networking.k8s.io
      kind: HTTPRoute
      name: <app>
```

- **The Secret `<app>-oidc`** holds the keys `client-id` and
  `client-secret`, from an ExternalSecret that maps the fields
  `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` of the app's 1Password item with
  `template.data` (see [ExternalSecrets](external-secrets.md)). An app that
  already has an ExternalSecret gets a second one, `<app>-oidc`, on the same
  item.
- **Leave the other `oidc` fields at their defaults.** The callback is
  `https://<host>/oauth2/callback` on the route's own hostname, `/logout`
  ends the session, and the scope is `openid`.
- **Restrict who may sign in in Pocket ID**, with the client's allowed user
  groups, not in the policy. Pocket ID refuses everyone else before a token
  is issued.

## Before merging

Create the Pocket ID client (name `<app>`, the callback above, the allowed
groups) and put its ID and secret in the 1Password item. Merged without
them, the Secret never appears and the route stops serving until it does.

## What it doesn't cover

- **Only the route.** A pod that calls the app's Service directly never
  meets the policy. So the pod behind the route also gets an ingress policy,
  `<app>-ingress`, that admits the gateway's pods and the kubelet's probes
  (`fromEntities: [host]`) and nothing else, as `kguardian-frontend-ingress`
  does: a server without authentication behind one that has it (see
  [network policies](../../infrastructure/networking/network-policies.md)). Propose it with
  the SecurityPolicy, in the same change.
- **Only browsers.** An API client, a webhook or a mobile app gets a
  redirect to Pocket ID instead of an answer. Paths such a client uses go on
  a second HTTPRoute without the policy, and the app has to authenticate
  them itself.
