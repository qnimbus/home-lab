# vpn

Apps that reach the internet only through AirVPN, each with its own gluetun sidecar. [components/gluetun](../../components/gluetun/README.md) has what a new one needs.

## Apps

| Kustomization | What it does                      | Notes                                                                    |
| ------------- | --------------------------------- | ------------------------------------------------------------------------ |
| airvpn        | The server addresses, as a Secret | From the 1Password item `airvpn`; each app's policy is filled in from it |
| slskd         | Soulseek client, used by SoulSync | `slskd.${DOMAIN_CLUSTER}`, its own login, `/app` backed up by kopiur     |

The namespace is `privileged` for Pod Security, because gluetun needs `NET_ADMIN`. Everything else in a pod here runs as usual: non-root, without capabilities.

## slskd

**No way out but the tunnel.** Two things enforce it: gluetun's firewall, which drops whatever doesn't go through the tunnel, and the `slskd-egress` policy, which holds even if gluetun is misconfigured. The pod resolves names through gluetun, never through CoreDNS. No router port is forwarded: peers reach slskd on the port AirVPN forwards, which is also its Soulseek listen port, both from `FORWARDED_PORT`.

**Storage.** `/shared` is the media folder `soulsync`, read-only, and the only thing shared. Downloads go to `downloads/slskd` on the NAS, where [SoulSync](../downloads/README.md) reads the finished ones.

**1Password item `slskd`**: the four fields of [components/gluetun](../../../docs/content/platforms/kubernetes/components.md#gluetun), and:

| Field               | Value                                                              |
| ------------------- | ------------------------------------------------------------------ |
| `USERNAME`          | Login of the web UI                                                |
| `PASSWORD`          | Its password                                                       |
| `API_KEY`           | 16 to 255 random characters, for SoulSync                          |
| `SOULSEEK_USERNAME` | Soulseek account; a name nobody has taken is registered on connect |
| `SOULSEEK_PASSWORD` | Its password                                                       |

## Operating

After changing the servers, sync both `airvpn-servers` and each app's `<app>-vpn`, then reconcile the app's Kustomization.

```sh
just k8s sync-es vpn airvpn-servers  # after changing the servers in 1Password
just k8s sync-hr vpn slskd          # re-run the Helm release
just k8s sync-es vpn slskd-vpn      # after changing the VPN fields in 1Password
kubectl -n vpn logs deploy/slskd -c gluetun
```

Check that the pod leaves through AirVPN. The address must not be the one your own connection has:

```sh
kubectl -n vpn exec deploy/slskd -c gluetun -- wget -qO- https://ipinfo.io/ip
```

Check the kill switch by taking the tunnel down. The request must fail; restarting the pod brings the tunnel back:

```sh
kubectl -n vpn exec deploy/slskd -c gluetun -- ip link set tun0 down
kubectl -n vpn exec deploy/slskd -c app -- wget -qO- -T 10 https://ipinfo.io/ip
kubectl -n vpn rollout restart deploy/slskd
```

## Gotchas

- **A pod stuck in `Init` is a tunnel that isn't up**: slskd only starts once gluetun's health check passes. Read gluetun's log.
