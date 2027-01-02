# vpn

Apps that reach the internet only through AirVPN, each with its own gluetun sidecar: qBittorrent and slskd. `port-check` alerts when one can't be reached.

Documented on the docs site: [App Notes → vpn](https://docs.clustrs.dev/platforms/kubernetes/app-notes/#vpn) ([source](../../../docs/content/platforms/kubernetes/app-notes.md#vpn)): settings, operating and gotchas. What a new app needs is on [Components → gluetun](https://docs.clustrs.dev/platforms/kubernetes/components/#gluetun).

```bash
kubectl -n vpn get pods   # a pod stuck in Init probably has no tunnel
```
