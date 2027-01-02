---
description: Every app Flux deploys to the cluster, grouped by namespace
---

# Applications

Everything under `kubernetes/apps`, one row per app directory (one `ks.yaml`,
which can hold more than one Flux Kustomization). Each namespace heading links
to its section in [App Notes](app-notes.md), or to its folder and README on
GitHub until its notes have moved there.

- **Exposure**: `external` when the app has a route on `envoy-external`
  (reachable from the internet), `internal` when its routes are only on
  `envoy-internal` (LAN and tailnet). `own address` when it also, or only,
  has a LoadBalancer address. `—` when it has neither.
- **Uses**: the components its `ks.yaml` pulls in from `kubernetes/components`.

Only Purpose is written by hand; `just docs apps` generates the rest (see
[Tooling](../../reference/tooling.md)).

<div class="app-tables" markdown>

<!-- apps:start -->

## [`actions-runner-system`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/actions-runner-system)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [actions-runner-controller](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/actions-runner-system/actions-runner-controller) | GitHub Actions runners: the ARC controller and the `home-lab` runner scale set | — | — |
| [workflow-dispatch](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/actions-runner-system/workflow-dispatch) | Starts Renovate, Yanked Images and Label Sync on time through `workflow_dispatch`, since GitHub throttles their schedules | — | — |

## [`ai`](app-notes.md#ai)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [hermes](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/hermes) | Always-on agent for ops work, with chat, scheduled jobs and a shell, on LiteLLM's models and MCP servers | internal | [backup](components.md#kopiur) |
| [litellm](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm) | OpenAI-compatible gateway to the language models | internal | [backup](components.md#kopiur), [dragonfly](components.md#dragonfly), [postgres](components.md#postgres) |
| [litellm-operator](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm-operator) | Runs LiteLLM from LiteLLMProxy and LiteLLMModel resources | — | — |
| [signal-cli](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/signal-cli) | Signal daemon that lets Hermes chat over Signal with its own number | — | [backup](components.md#kopiur) |

## [`automation`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/automation)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [n8n](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/automation/n8n) | Workflow automation | internal | [backup](components.md#kopiur), [postgres](components.md#postgres) |
| [waha](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/automation/waha) | WhatsApp HTTP API | internal | [backup](components.md#kopiur) |

## [`cert-manager`](app-notes.md#cert-manager)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [cert-manager](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/cert-manager/cert-manager) | cert-manager and the Let's Encrypt `ClusterIssuer`s | — | — |

## [`database`](app-notes.md#database)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [cloudnative-pg](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/cloudnative-pg) | CloudNative-PG operator and the Barman Cloud backup plugin | — | — |
| [dragonfly](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/dragonfly) | Dragonfly operator, which runs the apps' Redis-compatible stores | — | — |
| [pgadmin](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/pgadmin) | pgAdmin, a web UI for looking inside the databases | internal | [backup](components.md#kopiur), [scale-to-zero (HTTP)](components.md#http-scaler) |

## [`default`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [firefly](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/firefly) | Firefly III, personal finance manager | internal | [backup](components.md#kopiur), [postgres](components.md#postgres) |
| [firefly-importer](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/firefly-importer) | Bank CSV/API import for Firefly III | internal | [scale-to-zero (HTTP)](components.md#http-scaler) |
| [forgejo](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/forgejo) | Git hosting | internal | [postgres](components.md#postgres) |
| [homepage](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/homepage) | Dashboard that links to the apps | internal | — |
| [mail-archiver](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/mail-archiver) | IMAP mailbox archive and search | internal | [postgres](components.md#postgres) |
| [paperless](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/paperless) | Paperless-ngx, document archive with OCR | internal | [backup](components.md#kopiur), [dragonfly](components.md#dragonfly), [postgres](components.md#postgres), [scale-to-zero (SMB)](components.md#nfs-scaler-and-smb-scaler) |
| [paperless-dedupe](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/paperless-dedupe) | Near-duplicate document finder for Paperless | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc) |
| [paperless-gpt](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/paperless-gpt) | LLM metadata suggestions for Paperless | internal | [backup](components.md#kopiur), [scale-to-zero (SMB)](components.md#nfs-scaler-and-smb-scaler) |
| [unifi-voucher-site](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/unifi-voucher-site) | Guest Wi-Fi voucher portal | internal | [scale-to-zero (HTTP)](components.md#http-scaler) |
| [wallos](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/wallos) | Subscription tracker | internal | [backup](components.md#kopiur) |
| [wastebin](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/wastebin) | Pastebin | internal | [backup](components.md#kopiur) |

## [`downloads`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [configarr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/configarr) | Syncs TRaSH quality profiles and custom formats into Sonarr and Radarr | — | — |
| [lidarr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/lidarr) | Music automation | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [prowlarr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/prowlarr) | Indexer proxy for Sonarr, Radarr and Lidarr | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [radarr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/radarr) | Movie automation | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [sabnzbd](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/sabnzbd) | Usenet downloader | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [seerr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/seerr) | Request portal for films and series | internal | [backup](components.md#kopiur) |
| [sonarr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/sonarr) | TV series automation | internal | [backup](components.md#kopiur), [gateway login](components.md#gateway-oidc), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [soulsync](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/downloads/soulsync) | Music search, downloads and tagging | internal | [backup](components.md#kopiur), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |

## [`external-secrets`](app-notes.md#external-secrets)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [external-secrets](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/external-secrets/external-secrets) | External Secrets Operator and the `onepassword` ClusterSecretStore | — | — |
| [onepassword-connect](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/external-secrets/onepassword-connect) | 1Password Connect, the API the store reads from | — | — |

## [`flux-system`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [flux-instance](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/flux-instance) | The `FluxInstance`: Flux version, controller tuning and Git sync | — | — |
| [flux-operator](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/flux-operator) | Flux Operator, which installs and manages Flux | — | — |
| [flux-receiver](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/flux-receiver) | GitHub push webhook that makes Flux reconcile at once | external | — |
| [konflate](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/konflate) | Rendered-diff checks and comments on pull requests | external | — |

## [`kube-system`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [cilium](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system/cilium) | CNI, kube-proxy replacement and LoadBalancer addresses (BGP, L2) | — | — |
| [coredns](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system/coredns) | Cluster DNS | — | — |
| [etcd-defrag](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system/etcd-defrag) | Defragments etcd members daily when they are large or hold much free space | — | — |
| [metrics-server](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system/metrics-server) | Resource metrics API (`kubectl top`, HPA) | — | — |
| [spegel](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/kube-system/spegel) | Peer-to-peer registry mirror between nodes | — | — |

## [`mail`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/mail)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [smtp-relay](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/mail/smtp-relay) | maddy as a send-only SMTP relay | own address | — |

## [`media`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/media)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [audiobookshelf](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/media/audiobookshelf) | Audiobook, ebook and podcast server | internal | [backup](components.md#kopiur), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [navidrome](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/media/navidrome) | Music server for the web and Subsonic apps | internal | [backup](components.md#kopiur), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [plex](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/media/plex) | Plex Media Server, and a CronJob that removes its unused artwork | external, own address | [backup](components.md#kopiur), [gpu](components.md#gpu), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [tautulli](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/media/tautulli) | Play history and statistics for Plex | internal | [backup](components.md#kopiur) |

## [`network`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [certificates](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/certificates) | Wildcard certificates, round-tripped through 1Password | — | — |
| [cloudflare-tunnel](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/cloudflare-tunnel) | cloudflared, forwarding WAN traffic to `envoy-external` | — | — |
| [doco-cd-webhook](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/doco-cd-webhook) | Routes GitHub's push webhook to doco-cd on the NAS | external | — |
| [envoy-gateway](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/envoy-gateway) | Envoy Gateway and the `envoy-internal`/`envoy-external` Gateways | own address | — |
| [external-dns](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/external-dns) | DNS records for the LAN (UniFi) and the public internet (Cloudflare) | — | — |
| [external-services](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/external-services) | DNS names for LAN devices | — | — |
| [home-assistant](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/home-assistant) | Route to Home Assistant on the LAN | internal | — |
| [tailscale-operator](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/tailscale-operator) | Tailscale operator, and the subnet router and exit node | — | — |

## [`observability`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [blackbox-exporter](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/blackbox-exporter) | TCP and ICMP probes | — | — |
| [fluent-bit](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/fluent-bit) | Ships container logs to VictoriaLogs | — | — |
| [goldilocks](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/goldilocks) | Resource request and limit recommendations per container, from the VPA recommender | internal | [gateway login](components.md#gateway-oidc) |
| [grafana-operator](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/grafana-operator) | Grafana operator and the Grafana it runs | internal | — |
| [kguardian](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/kguardian) | Network policies and seccomp profiles generated from observed pod traffic (eBPF) | internal | [gateway login](components.md#gateway-oidc) |
| [kromgo](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/kromgo) | Prometheus query results as public badges | external | — |
| [kube-prometheus-stack](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/kube-prometheus-stack) | Prometheus, Alertmanager, node-exporter, kube-state-metrics | internal | — |
| [nut-exporter](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/nut-exporter) | UPS metrics over NUT | — | — |
| [silence-operator](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/silence-operator) | Alertmanager silences kept in Git | — | — |
| [smartctl-exporter](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/smartctl-exporter) | SMART metrics from the nodes' disks | — | — |
| [unpoller](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/unpoller) | UniFi controller metrics | — | — |
| [victoria-logs](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/victoria-logs) | The log store | internal, own address | — |
| [vmalert](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/vmalert) | Alert rules on logs, sent to Alertmanager | — | — |

## [`rook-ceph`](app-notes.md#rook-ceph)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [rook-ceph](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/rook-ceph/rook-ceph) | Rook operator, CSI drivers and the `CephCluster` behind `ceph-block` | internal | — |

## [`security`](app-notes.md#security)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [pocket-id](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/security/pocket-id) | OIDC identity provider with passkey logins, at the `${DOMAIN_ID}` apex | external | [backup](components.md#kopiur) |

## [`system`](app-notes.md#system)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [crd-schema-publisher](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/crd-schema-publisher) | Publishes JSON schemas for every CRD to `schemas.clustrs.dev` | — | — |
| [csi-driver-nfs](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/csi-driver-nfs) | NFS CSI driver and the `nfs` StorageClass | — | — |
| [csi-driver-smb](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/csi-driver-smb) | SMB CSI driver and its mount credentials | — | — |
| [intel-gpu-resource-driver](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/intel-gpu-resource-driver) | DRA driver for the nodes' Intel iGPUs | — | — |
| [keda](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/keda) | KEDA and its HTTP add-on, for scale-to-zero | — | — |
| [kopiur](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/kopiur) | Kopia backup operator and the NAS repository | internal | — |
| [openebs](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/openebs) | `openebs-hostpath` local-PV StorageClass | — | — |
| [reloader](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/reloader) | Restarts workloads when their Secrets or ConfigMaps change | — | — |
| [snapshot-controller](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/snapshot-controller) | CSI VolumeSnapshot controller | — | — |

## [`system-upgrade`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system-upgrade)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [tuppr](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system-upgrade/tuppr) | Rolling Talos and Kubernetes upgrades | — | — |

## [`vpn`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn)

| App | Purpose | Exposure | Uses |
| --- | --- | --- | --- |
| [airvpn](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn/airvpn) | AirVPN server addresses for the egress policies | — | — |
| [port-check](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn/port-check) | Alerts when a forwarded port is closed or slskd loses its login | — | — |
| [qbittorrent](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn/qbittorrent) | Torrent client that reaches the internet only through AirVPN | internal | [VPN](components.md#gluetun), [backup](components.md#kopiur), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |
| [slskd](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn/slskd) | Soulseek client that reaches the internet only through AirVPN | internal | [VPN](components.md#gluetun), [backup](components.md#kopiur), [scale-to-zero (NFS)](components.md#nfs-scaler-and-smb-scaler) |

## Not deployed

Apps with a `ks.yaml` that their namespace's `kustomization.yaml` doesn't list:

| App | Purpose |
| --- | --- |
| [whoami](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/whoami) | Request-echo test app |

<!-- apps:end -->

</div>
