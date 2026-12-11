# cert-manager

[cert-manager](https://cert-manager.io) and the two Let's Encrypt `ClusterIssuer`s every certificate in the cluster is issued from.

Documented on the docs site: [cert-manager](../../../docs/content/platforms/kubernetes/apps/cert-manager.md) (how it fits together, operating, gotchas).

```bash
kubectl get clusterissuer   # both should be Ready
```
