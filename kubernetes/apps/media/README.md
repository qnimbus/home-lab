# media

Audiobookshelf serves audiobooks, ebooks and podcasts; Navidrome streams the music library; Plex, with hardware transcoding on the nodes' Intel GPUs, its library on the NAS and its own state on Ceph. The namespace carries the `resource.kubernetes.io/admin-access` label, which the GPU claim's `adminAccess: true` needs to be admitted.

## Apps

| Kustomization  | What it does                                              | Notes                                                                                                                                  |
| -------------- | --------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| audiobookshelf | Audiobook, ebook and podcast server                       | `audiobookshelf.${DOMAIN_CLUSTER}` and the tailnet, `/config` backed up by kopiur. `TZ` set: it dates listening sessions and schedules |
| navidrome      | Music server for the web and Subsonic apps                | `navidrome.${DOMAIN_CLUSTER}` and the tailnet, `/data` backed up by kopiur                                                             |
| plex           | Plex Media Server                                         | GPU via [components/gpu](../../components/gpu/), `/config` backed up by kopiur                                                         |
| plex-tools     | `plex-image-cleanup`, a CronJob that prunes unused images | Runs in `MODE: remove` on Plex's config volume, so it is pinned to the node Plex runs on                                               |
| tautulli       | Tautulli, play history and statistics for Plex            | `tautulli.${DOMAIN_CLUSTER}` only, `/config` backed up by kopiur. `TZ` set: it dates plays                                             |

## How it fits together

**Six ways in.** Plex advertises all of them (`PLEX_ADVERTISE_URL`) and clients pick one they can reach:

| Path                           | For             | Notes                                                                          |
| ------------------------------ | --------------- | ------------------------------------------------------------------------------ |
| `plex.${DOMAIN_APP}`           | WAN             | Cloudflare Tunnel → `envoy-external`. Always needs a Plex token (see Gotchas)  |
| `plex.${DOMAIN_CLUSTER}`       | LAN browsers    | `envoy-internal`                                                               |
| `${LB_IP_PLEX}:32400`          | LAN clients     | LoadBalancer on VLAN 60, plain HTTP                                            |
| `${LB_IP_PLEX_IOT}:32400`      | IOT clients     | A second address on the IOT VLAN: the gateway blocks IOT from reaching VLAN 60 |
| `plex.${DOMAIN_TAILSCALE}`     | Tailnet devices | Tailscale Ingress, its own device tagged `tag:plex`, certificate by Tailscale  |
| `plex.media.svc.cluster.local` | Other pods      | Plain HTTP, bypasses Envoy                                                     |

The LoadBalancer addresses have no DNS name: clients learn them from plex.tv. Plex serves HTTP and HTTPS on the same port, but its certificate only covers `*.<hash>.plex.direct`, so the bare IPs are advertised over plain HTTP.

**Storage.**

| Mount          | Where                                 | Why there                                                                             |
| -------------- | ------------------------------------- | ------------------------------------------------------------------------------------- |
| `/config`      | `ceph-block` claim from kopiur        | Backed up hourly. `ReadWriteOnce`, which the chart's default `Recreate` strategy fits |
| `/mnt/media`   | NFS, `/mnt/tank/Media`                | A raw mount: the `nfs` StorageClass makes and deletes a folder per claim              |
| `/mnt/backups` | NFS, `/mnt/tank/Backup/Apps` → `plex` | Plex's own database backups (`ButlerDatabaseBackupPath`), outside the cluster         |
| `scratch`      | 20Gi `emptyDir`                       | Transcodes, logs and `/tmp`. On disk, not in memory: the small nodes have 32GB of RAM |

Both NFS exports squash every client to a NAS user, so Plex's UID 1000 doesn't have to exist there.

**NAS down, Plex off.** [`components/keda/nfs-scaler`](../../components/keda/README.md) scales Plex to zero while the blackbox `nas-nfs` probe fails, and back when it recovers. The HelmRelease ignores drift on `/spec/replicas`, otherwise Flux would scale it back up within the hour.

## Audiobookshelf

**Ways in.** `audiobookshelf.${DOMAIN_CLUSTER}` on the LAN and `audiobookshelf.${DOMAIN_TAILSCALE}` on the tailnet (a Tailscale Ingress tagged `tag:plex`). Nothing public. It has its own login, not the gateway's: its mobile apps can't get through that. The web client lives under `/audiobookshelf`, the app's default base path, and `/` redirects there.

**Storage.** The database and metadata (covers, authors, Audiobookshelf's own backups) are on one `ceph-block` claim backed up by kopiur, mounted at `/config`. The libraries are `audiobooks`, `books` and `podcasts` under `/mnt/tank/Media`, mounted at the same names and writable, so uploads, metadata embedding and podcast downloads work. A folder that doesn't exist yet is created when the pod starts. Nothing may be mounted below `/config`: the kubelet would create the folders above the mount as root, and the app couldn't write in them. Only the web client's cache, outside `/config`, is an `emptyDir`.

**First setup**, stored in the database, not in Git:

1. Open Audiobookshelf and create the root user. Whoever opens it first gets to do that.
2. Add the libraries, with the folders `/audiobooks`, `/books` and `/podcasts`. Turn on each library's periodic scan: a change another NFS client makes raises no file event.
3. In Pocket ID, create a client `audiobookshelf` with these callback URLs, on both `https://audiobookshelf.${DOMAIN_CLUSTER}` and `https://audiobookshelf.${DOMAIN_TAILSCALE}`: `/audiobookshelf/auth/openid/callback` and `/audiobookshelf/auth/openid/mobile-redirect`.
4. Under Settings → Authentication, enable OpenID Connect: issuer `https://${DOMAIN_ID}` (then auto-populate), the client's ID and secret, web redirect URL subfolder `/audiobookshelf`, match existing users by username, and auto register on. Who may sign in is then decided by the Pocket ID client's allowed groups.

## Navidrome

**Ways in.** `navidrome.${DOMAIN_CLUSTER}` on the LAN and `navidrome.${DOMAIN_TAILSCALE}` on the tailnet (a Tailscale Ingress tagged `tag:plex`, as [Seerr's](../downloads/README.md) is, so the ACLs can't tell the three apart). Nothing public. It has its own login, not the gateway's: Subsonic apps can't get through that.

**Storage.** The database is on a `ceph-block` claim backed up by kopiur. The libraries are two folders under `/mnt/tank/Media`, mounted read-only: `music` at `/music`, which Lidarr fills, and `soulsync` at `/soulsync`, which [SoulSync](../downloads/README.md) fills. A scan runs every hour, because a change another NFS client makes raises no file event. The artwork and transcoding cache is an `emptyDir`, rebuilt after a restart.

**The SoulSync library** is added once, in the UI: under Libraries, create `SoulSync` with the path `/soulsync`. `/music` is the default library, from `ND_MUSICFOLDER`. Admins see every library; give other users the new one in their user settings.

**Sign-in with Pocket ID** uses the [OIDC Login plugin](https://github.com/navidrome/oidc-plugin). The `oidc-plugin` init container downloads it to `/data/plugins` and checks its sha256, so GitHub has to be reachable only when the pinned version changes or the volume is new. Its settings live in Navidrome's database, not in Git, and are set once:

1. Open Navidrome and create the `admin` user. Whoever opens it first gets to do that.
2. In Pocket ID, create a client `navidrome` with both callback URLs: `https://navidrome.${DOMAIN_CLUSTER}/auth/plugin/oidc-login/pocketid/callback` and the same path on `navidrome.${DOMAIN_TAILSCALE}`.
3. Under Plugins → OIDC Login, add a provider: ID `pocketid`, issuer `https://${DOMAIN_ID}`, the client's ID and secret, username claim `preferred_username`.
4. Allow all users, turn on **Create new users**, save and enable the plugin. Who may sign in is then decided by the Pocket ID client's allowed groups.

**Subsonic apps** can't use Pocket ID. Each user creates an API key in the user menu under Players & API keys, or sets a password, and gives the app that.

**`PASSWORD_ENCRYPTION_KEY`** (1Password item `navidrome`) encrypts the stored passwords. Don't change it: Navidrome can't read them with another key.

## Operating

```sh
just k8s sync-hr media plex              # re-run the Helm release
just k8s browse-pvc media plex           # look inside /config
just k8s kopiur snapshots media          # the config volume's backups
```

After changing a route, check that the public one still refuses a spoofed LAN address. It must print `401`:

```sh
curl -s -o /dev/null -w '%{http_code}\n' -H 'X-Forwarded-For: 10.10.0.50' \
  https://plex.vwn.app/library/sections
```

**Rebuilding without a restored `/config`.** Plex then has no server token and needs claiming again. Get a token at <https://plex.tv/claim>, put it in the `CLAIM_TOKEN` field of the `plex` 1Password item, and start Plex within four minutes, which is how long a claim token lasts. With a restored volume the field is never read.

## Gotchas

- **The public route pins `X-Forwarded-For`.** Plex skips authentication for `PLEX_NO_AUTH_NETWORKS` and matches that list against the _first_ `X-Forwarded-For` entry, which a WAN client writes itself (Cloudflare appends to it). [httproute.yaml](./plex/app/httproute.yaml) overwrites the header with a TEST-NET address on `plex-public`, so nothing on that route gets in without a token. Removing the header instead would be worse: Plex would see Envoy's pod IP, which is on the list. The cost: Plex treats everyone on that route as remote, including you at home.
- **Both routes set `X-Plex-Http-Pipeline: infinite`**, or Plex closes idle keep-alive connections after 20 seconds, and strip `Range` on `/library/streams`, or [external subtitles fail behind a proxy](https://forums.plex.tv/t/external-srt-subtitles-are-not-working-w-reverse-proxy/886540).
- **`secureConnections=1` is load-bearing.** The values are `0` Required, `1` Preferred, `2` Disabled. Preferred accepts both; with Required, the probes, the plain-HTTP advertise URLs and the cleanup job's `PLEX_URL` would all be rejected.
- **Preferences in Git are written on every start**, but removing one from Git doesn't unset it: the value stays in `Preferences.xml` on the config volume.
- **Not `externalTrafficPolicy: Local`.** Both LoadBalancer addresses are announced over L2, not BGP, and Cilium picks the announcing node without regard to where the pod runs ([cilium#27800](https://github.com/cilium/cilium/issues/27800)). With `Local`, a node without the Plex pod refuses the connection. `Cluster` costs the real client IP on that path.
- **The Tailscale Ingress needs "HTTPS Certificates" enabled** for the tailnet in the Tailscale admin console; check there if it never gets an address. Changing `tailscale.com/tags` doesn't retag a live proxy: delete its StatefulSet so the operator recreates it.
- **Cloudflare's terms restrict video over its CDN** outside its paid video products. The public route streams through the proxied tunnel anyway.
