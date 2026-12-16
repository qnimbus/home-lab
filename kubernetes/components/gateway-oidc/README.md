# gateway-oidc

A Kustomize component that puts a Pocket ID login in front of an app's HTTPRoute `${APP}`, through an Envoy Gateway `SecurityPolicy`.

Documented on the docs site: [Components → gateway-oidc](https://docs.clustrs.dev/platforms/kubernetes/components/#gateway-oidc) ([source](../../../docs/content/platforms/kubernetes/components.md)): what it creates, its variable and caveats. When to use it is the [Gateway login](https://docs.clustrs.dev/reference/conventions/gateway-login/) convention.
