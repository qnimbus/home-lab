# vpn

Apps that reach the internet only through AirVPN, each with its own gluetun sidecar. [components/gluetun](../../components/gluetun/README.md) has what a new one needs.

## Apps

| Kustomization | What it does                                 | Notes                                                                         |
| ------------- | -------------------------------------------- | ----------------------------------------------------------------------------- |
| airvpn        | The server addresses, as a Secret            | From the 1Password item `airvpn`; each app's policy is filled in from it      |
| port-check    | Checks the forwarded ports and slskd's login | [Port check](#port-check)                                                     |
| qbittorrent   | Torrent client, used by SoulSync             | `qbittorrent.${DOMAIN_CLUSTER}`, its own login, `/config` backed up by kopiur |
| slskd         | Soulseek client, used by SoulSync            | `slskd.${DOMAIN_CLUSTER}`, its own login, `/app` backed up by kopiur          |

The namespace is `privileged` for Pod Security, because gluetun needs `NET_ADMIN`. Everything else in a pod here runs as usual: non-root, without capabilities.

## Port check

A closed forwarded port or a lost Soulseek login leaves the pod healthy, so two CronJobs look every 15 minutes. Each asks [ifconfig.co](https://ifconfig.co) whether the app's forwarded port answers, through the app's own gluetun HTTP proxy: the request leaves by the tunnel, and ifconfig.co connects back to the VPN address. `port-check-slskd` also asks slskd whether it is logged in.

**The request must go through the tunnel.** A connection to the port from your own address lets your provider link that address to the one torrent and Soulseek peers see.

`VpnPortCheckFailing` fires when a check hasn't passed for an hour. A failed Job is removed after 10 minutes, before `KubeJobFailed` would report it a second time, so read its reason in VictoriaLogs, or run the check again:

```sh
kubectl -n vpn create job --from=cronjob/port-check-slskd port-check-manual
kubectl -n vpn logs -f job/port-check-manual
kubectl -n vpn delete job port-check-manual
```

It also fires while the NAS is down, because both apps are then scaled to 0.

## slskd

**No way out but the tunnel.** Two things enforce it: gluetun's firewall, which drops whatever doesn't go through the tunnel, and the `slskd-egress` policy, which holds even if gluetun is misconfigured. The pod resolves names through gluetun, never through CoreDNS. No router port is forwarded: peers reach slskd on the port AirVPN forwards, which is also its Soulseek listen port, both from `FORWARDED_PORT`.

**Storage.** Two media folders are shared, both read-only: `soulsync` (at `/shared`) and the music library `music` (at `/music`). Downloads go to `downloads/slskd` on the NAS, where [SoulSync](../downloads/README.md) reads the finished ones. slskd rescans it hourly, so a new download is shared within an hour; **Rescan Shares** under System → Shares does it at once. Uploads are capped at 12000 KiB/s (about 100 Mbit/s).

**1Password item `slskd`**: the four fields of [components/gluetun](../../../docs/content/platforms/kubernetes/components.md#gluetun), and:

| Field               | Value                                                              |
| ------------------- | ------------------------------------------------------------------ |
| `USERNAME`          | Login of the web UI                                                |
| `PASSWORD`          | Its password                                                       |
| `API_KEY`           | 16 to 255 random characters, for SoulSync                          |
| `SOULSEEK_USERNAME` | Soulseek account; a name nobody has taken is registered on connect |
| `SOULSEEK_PASSWORD` | Its password                                                       |

## qBittorrent

The same two locks as slskd, with a WireGuard device and forwarded port of its own, from the 1Password item `qbittorrent` (the four fields of components/gluetun, no others). The forwarded port is the listen port, and qBittorrent is bound to the tunnel interface `tun0`.

**Storage.** Downloads go to `downloads/torrents` on the NAS, mounted at the path [SoulSync](../downloads/README.md) sees it at.

**Config.** [resources/qBittorrent.conf](./qbittorrent/app/resources/qBittorrent.conf) is copied to the volume only when there is none yet; after that the UI's settings count. It replaces the image's default, which skips the login for every private address, the gateway's among them.

**First login** is `admin` with the temporary password from `kubectl -n vpn logs deploy/qbittorrent -c app`. Set your own under Options → WebUI, or it changes at every restart.

**Torrent indexers go through the tunnel too**, by way of gluetun's HTTP proxy on port 8888, which only Prowlarr and the port check may reach (it has no login). Set it up in Prowlarr:

1. Settings → Indexers → Indexer Proxies: add **HTTP**, host `qbittorrent.vpn.svc.cluster.local`, port `8888`, tag `vpn`.
2. Give every torrent indexer the tag `vpn`. One without it is searched from your own address, with no warning. Usenet indexers stay untagged.

The proxy is up only while qBittorrent's pod is. slskd's gluetun runs the same proxy, for the [port check](#port-check) alone.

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
