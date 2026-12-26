# cluster-settings

The per-namespace wiring every namespace pulls in: the `cluster-settings` ConfigMap that feeds Flux's `${VAR}` substitution, plus the namespace's Flux alerts from [`alerts`](../alerts/README.md).

Documented on the docs site: [Components → cluster-settings](https://docs.clustrs.dev/platforms/kubernetes/components/#cluster-settings) ([source](../../../docs/content/platforms/kubernetes/components.md)): usage, the kinds of values and caveats.
