# gateway-oidc

A Kustomize component that puts a Pocket ID login in front of an app's HTTPRoute `${APP}`, through an Envoy Gateway `SecurityPolicy`.

Documented on the docs site: [Components → gateway-oidc](https://docs.clustrs.dev/platforms/kubernetes/components/#gateway-oidc) ([source](../../../docs/content/platforms/kubernetes/components.md)): what it creates, its variable and caveats. When an app gets it is set by this repository's [Gateway login convention](https://docs.clustrs.dev/reference/conventions/gateway-login/) ([source](../../../docs/content/reference/conventions/gateway-login.md)).
