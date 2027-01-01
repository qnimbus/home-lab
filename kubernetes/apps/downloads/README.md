# downloads

The Usenet pipeline that fills the media library: Prowlarr finds releases, Sonarr, Radarr and Lidarr decide what to grab, Sabnzbd downloads it, and Configarr keeps the quality profiles in line with the TRaSH guides. Seerr is the front door: people ask for a film or series there and it hands the request to Radarr or Sonarr. SoulSync searches for music on its own and downloads it through the same Prowlarr and Sabnzbd, into a library of its own, and manages the tags of the `music` library too. Plex, which serves the result, lives in [media](../media/).

## Apps

| Kustomization | What it does                                         | Notes                                                                        |
| ------------- | ---------------------------------------------------- | ---------------------------------------------------------------------------- |
| prowlarr      | Indexer proxy for the three below                    | No media mount: it only talks to indexers and to the other apps' APIs        |
| sonarr        | TV series automation                                 | Mounts the media share                                                       |
| radarr        | Movie automation                                     | Mounts the media share                                                       |
| lidarr        | Music automation                                     | Mounts the media share; no Configarr profiles and no Seerr requests          |
| soulsync      | Music search and downloads                           | Own login, not the gateway's; writes to `soulsync` and `music`               |
| sabnzbd       | Usenet downloader                                    | Mounts the media share; the high memory limit is deliberate (see Gotchas)    |
| seerr         | Request portal for films and series                  | No media mount: it only talks to Plex's, Sonarr's and Radarr's APIs          |
| configarr     | CronJob that syncs TRaSH profiles and custom formats | No route and no storage; reads Sonarr's and Radarr's API keys from 1Password |

The seven web apps are LAN-only on `envoy-internal` (`<app>.${DOMAIN_CLUSTER}`) and appear on Homepage through their route annotations. Prowlarr, Radarr, Sonarr, Lidarr and Sabnzbd sign in through Pocket ID at the gateway (see Gotchas); SoulSync and Seerr have their own. Seerr is also on the tailnet as `seerr.${DOMAIN_TAILSCALE}`: a Tailscale Ingress with its own device, so the tailnet's ACLs can share it with people who don't get the subnet route to the LAN.

## How it fits together

**One filesystem for downloads and library.** Sonarr, Radarr, Lidarr and Sabnzbd all mount the NAS export `/mnt/tank/Media` at `/mnt/media`. Sabnzbd downloads into it, and Sonarr, Radarr and Lidarr import by hardlinking the finished file into the library. A hardlink only works within one filesystem, so the download area and the library must stay on this single mount: splitting them over two mounts turns every import into a copy. It is a raw `type: nfs` mount, not a claim on the `nfs` StorageClass, for the reason [media](../media/README.md) gives.

**Config on Ceph, backed up.** Each web app's `/config` is a `ceph-block` claim from [components/kopiur/backup](../../components/kopiur/README.md), snapshotted hourly to the NAS and refilled from the latest snapshot when the claim is created. It must not go back on NFS: see Gotchas.

**The apps' own backups go to the NAS.** `/mnt/backups` is `<app>` under the NAS export `/mnt/tank/Backup/Apps`, the same export Plex uses. The mount does nothing by itself: set Settings → General → Backups → Folder to `/mnt/backups` in Sonarr, Radarr, Lidarr and Prowlarr, and the backup folder under Folders in Sabnzbd. The setting lives in each app's database, so it comes back with a restored `/config`.

**NAS down, the NFS apps off.** [`components/keda/nfs-scaler`](../../components/keda/README.md) scales Prowlarr, Sonarr, Radarr, Lidarr, SoulSync and Sabnzbd to zero while blackbox-exporter's `${NAS_HOST}:2049` probe fails, and back when it recovers. Prowlarr has no media mount but is on the list for its `/mnt/backups` mount. Seerr and Configarr mount nothing from the NAS and keep running. Each HelmRelease ignores drift on `/spec/replicas`; without that, Flux would put the replicas back within the hour.

**API keys come from Git, not from first boot.** Each app's ExternalSecret sets its API key from 1Password (`<APP>__AUTH__APIKEY`, `SABNZBD__API_KEY`, Seerr's `API_KEY`), so the keys are known before the apps exist. Configarr depends on that: its [ExternalSecret](./configarr/app/externalsecret.yaml) reads the `sonarr` and `radarr` items directly and has no 1Password item of its own. Its template maps them to the names [config.yml](./configarr/app/resources/config.yml) looks up with `!env`.

**Not in Git.** Everything the apps keep in their own databases is set in their UIs: Sabnzbd's news servers and folders, Sonarr's, Radarr's and Lidarr's root folders (Lidarr's is `/mnt/media/music`) and download clients, Prowlarr's indexers and its links to Sonarr, Radarr and Lidarr, Seerr's links to Plex, Sonarr and Radarr and its users. It is only as safe as the `/config` backups. Quality profiles and custom formats are the exception: Configarr rewrites them on every run and deletes ones it doesn't manage, so change those in `config.yml`, not in the UI.

## SoulSync

**Music only.** `SOULSYNC_MUSIC_ONLY` turns off films, series, audiobooks, podcasts and games, which Sonarr, Radarr and [Audiobookshelf](../media/README.md) cover. `TZ` is set because its automations run on wall-clock time.

**Storage.** `/app/config` and `/app/data` (settings, databases, and the key that encrypts the saved credentials) are two folders of one backed-up claim. Four folders of the media export are mounted: `soulsync` at `/app/Transfer`, the library it fills, `music` at `/music`, the existing library it tags and organizes, `downloads` at `/mnt/media/downloads`, the path Sabnzbd reports for a finished download, and `downloads/slskd/complete` at `/app/downloads`, where [slskd](../vpn/README.md) puts what it gets from Soulseek. Everything else it writes (logs, caches, staging, the import folder) is an `emptyDir` and is gone with the pod. [Navidrome](../media/README.md) serves them as a second library; Plex reads only `music`, so it doesn't see them.

**First run**, in this order. Until sign-in is required, whoever opens the route is the admin.

1. In Sabnzbd, add a category `soulsync`, so Lidarr doesn't try to import its downloads.
2. Under Settings → Downloads, choose Usenet as the source, with Prowlarr at `http://prowlarr.downloads.svc.cluster.local:9696` and Sabnzbd at `http://sabnzbd.downloads.svc.cluster.local:8080`, category `soulsync`. The API keys are in the `prowlarr` and `sabnzbd` 1Password items. For Soulseek, set the slskd URL to `http://slskd.vpn.svc.cluster.local:5030`, with `API_KEY` from the `slskd` 1Password item, and leave the download folder at `./downloads`.
3. In Pocket ID, create a client `soulsync` with the callback `https://soulsync.${DOMAIN_CLUSTER}/api/auth/oidc/callback`.
4. Under Settings → System → Security, turn on Behind a reverse proxy and restart the pod. Then set an admin password, turn on Sign in with OIDC with that client, connect it to the admin account, and turn on Require sign-in.
5. Connect Navidrome at `http://navidrome.media.svc.cluster.local:4533` with the username and password of its local `admin` user, after adding its [SoulSync library](../media/README.md#navidrome). SoulSync then sees what both libraries hold.
6. Under Settings → Library → Folders, add `/music` as an additional music library.

**One owner for `music`.** SoulSync renames and retags its files, so Lidarr, which mounts them too, must not: leave it off, or turn off its renaming and tag writing. Navidrome and slskd read the same files, so a change shows up in both.

**Torrents**, if wanted: under Settings → Downloads → Clients, add [qBittorrent](../vpn/README.md) at `http://qbittorrent.vpn.svc.cluster.local:8080` with its login and the category `soulsync`, and add torrent indexers in Prowlarr.

The Spotify and Tidal OAuth callback ports and the SoulSync Player app's port are not exposed.

## Operating

```sh
just k8s sync-hr downloads sonarr                  # re-run a Helm release
just k8s browse-pvc downloads sonarr               # look inside /config
just k8s kopiur snapshots downloads                # the config volumes' backups
just k8s sync-es downloads configarr               # after rotating an API key in 1Password
kubectl -n downloads create job --from=cronjob/configarr configarr-manual   # sync profiles now
```

## Gotchas

- **The apps listen on their upstream default ports**, not on 80: Prowlarr 9696, Radarr 7878, Sonarr 8989, Lidarr 8686, Sabnzbd 8080, SoulSync 8008. Probes, Services, routes and Configarr's `base_url` all have to agree; a probe on the wrong port is a `CrashLoopBackOff`.
- **Prowlarr, Radarr, Sonarr, Lidarr and Sabnzbd sign in through Pocket ID at the gateway** ([`components/gateway-oidc`](../../components/gateway-oidc/README.md)), because they have no login of their own: the \*arr apps run with `<APP>__AUTH__METHOD: External`, and Sabnzbd has no username set. "Disabled for Local Addresses" is no alternative: every request arrives from Envoy's pod address, so it lets everyone in as well, and with an empty Allowed Hosts field the apps reject every save of Settings → General. Each app has a Pocket ID client named after it (callback `https://<app>.${DOMAIN_CLUSTER}/oauth2/callback`), with its ID and secret in the app's 1Password item (`OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`).
- **The API paths skip the login.** A second route per app, `<app>-api`, sends `/api` (and `/feed`, the calendar, for Sonarr, Radarr and Lidarr) to the app without the login, for mobile apps and scripts; the app's API key guards them. Keep everything else off that route: the \*arr apps' `/initialize.json` hands the API key to whoever loads the UI, and only the login stops that.
- **`<app>-ingress` admits only `envoy-internal`, the kubelet's probes and the apps that call it**, so the login can't be skipped by calling the Service: Sonarr and Radarr take Configarr, Prowlarr and Seerr; Lidarr takes Prowlarr; Prowlarr and Sabnzbd take Sonarr, Radarr, Lidarr and SoulSync. A new caller (a new \*arr, a Homepage widget on the Service address) needs adding there first; until then its connections are dropped and `CiliumIngressPolicyDenied` names it.
- **Seerr does have a login**: Plex accounts, set up in its first-run wizard. Until that wizard is finished, whoever opens the route first becomes the admin.
- **Seerr's Tailscale device carries `tag:plex`**, the same tag as [Plex's](../media/README.md). The tailnet's ACLs can't tell the two apart: whoever is granted `tag:plex` on port 443 reaches both. Sharing one without the other needs a tag of its own, defined in the ACLs' `tagOwners` first.
- **Sabnzbd rejects a `Host` header it doesn't know** with "Hostname verification failed". `SABNZBD__HOST_WHITELIST_ENTRIES` must list both the route's hostname (browsers) and the in-cluster Service name (the download-client calls from Sonarr, Radarr, Lidarr and SoulSync). The image's entrypoint writes it into `sabnzbd.ini` on every start, so editing the whitelist in the UI doesn't last.
- **Sabnzbd's 6Gi memory limit is sized for unpacking**, not for downloading. Unpacking one large UHD remux needs more than 2Gi, even with Direct Unpack off.
- **No SQLite database on NFS.** With `/config` on the `nfs` StorageClass, Prowlarr, Radarr and Sonarr freeze for 30 seconds or more at a time: `/ping` needs the database, and a thread releasing a SQLite file lock blocks in the NFS client (`nfs_iocounter_wait`) while the mount itself answers in milliseconds. The size of the database and its write volume make no difference.
- **Liveness and readiness are one tight probe: a 1s timeout, three failures.** Restarts with `/ping` timeouts in the events mean the app is freezing; look at the storage before loosening the probe. The startup probe allows five minutes, so a database migration after an app upgrade isn't killed mid-way.
- **Seerr's probes differ**: they call `/api/v1/status?checkUpdateAvailable=false` with a 5s timeout. Without the parameter, every call also asks GitHub for Seerr's latest release, and only a successful answer is cached: when GitHub is slow or down, the probes time out and Kubernetes restarts a healthy pod. The endpoint answers from memory, but Seerr only starts listening once its database is open, migrated and its settings are loaded, so an answer still means the app is up. Seerr's state is under `/app/config`, not `/config`. Its `/app/config/logs` is an `emptyDir` too, and so is `/app/.next/cache`, which Next.js writes to under the read-only root filesystem.
- **`/config/logs` is an `emptyDir` on Prowlarr, Radarr, Sonarr and Lidarr**, and their log database is off (`<APP>__LOG__DBENABLED`), so logging never touches the backed-up volume. The text logs don't survive a pod being recreated, and the Logs page in each UI is empty; console output still reaches `kubectl logs`.
- **Configarr's root filesystem is read-only.** That works because its clone of the TRaSH guides lands on the `repos` `emptyDir`. Something new that writes elsewhere needs its own mount.
- **TRaSH IDs in `config.yml` get replaced upstream** when a guide is restructured. Check an ID against [TRaSH-Guides/Guides](https://github.com/TRaSH-Guides/Guides) before copying it from another repo.
