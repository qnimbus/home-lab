---
description: Terms and acronyms used in these docs
---

# Glossary

Each term below is marked wherever it appears in the prose of this site: its
first use on a page links here, and every use shows the first sentence of its
definition as a tooltip. Terms match exactly, case included, and not inside
code, links or headings. A term's plural matches too: the term with an "s", or "es" when it
ends in "s".

Adding a term: write it with its slug as anchor, `Term { #term }`, make its
first sentence stand on its own, and run
[`just docs glossary`](just-recipes.md#just-docs) to regenerate the tooltips.

1Password Connect { #1password-connect }
:   The API server in the cluster through which External Secrets reads the
    `homelab` vault. Upstream:
    [1Password Connect](https://developer.1password.com/docs/connect/).

ACL { #acl }
:   Access control list: who may read or change a file or folder. Each NAS
    dataset uses POSIX or NFSv4 ACLs, which work over NFS, SMB and locally
    alike.

ACME { #acme }
:   The protocol Let's Encrypt issues certificates over. cert-manager speaks it
    for every certificate in the cluster.

admission policy { #admission-policy }
:   A `ValidatingAdmissionPolicy`: a rule the API server checks on every
    request, before anything is stored. Two of them limit what the
    `flux_operate` MCP server may change.

Alertmanager { #alertmanager }
:   Receives the alerts from Prometheus and vmalert, groups them, mutes the
    ones a silence or a firing `critical` covers, and sends the rest to
    Pushover. See [Alerting](../operations/alerting/index.md).

app-template { #app-template }
:   The [bjw-s Helm chart](https://bjw-s-labs.github.io/helm-charts/docs/app-template/)
    almost every app is deployed with.

ASN { #asn }
:   Autonomous System Number, the identifier of a BGP speaker. The UDM is
    64513, Cilium 64514 and the NAS 64515.

B2 { #b2 }
:   Backblaze B2, the object storage the NAS copies its backups to, off-site.
    Upstream: [backblaze.com](https://www.backblaze.com/cloud-storage).

Barman { #barman }
:   The PostgreSQL backup tool CNPG uses, through its Barman Cloud plugin, to
    write base backups and WAL to Garage. Upstream:
    [pgbarman.org](https://pgbarman.org).

base backup { #base-backup }
:   A full physical copy of a PostgreSQL cluster. A restore starts from one
    and replays the WAL after it, to any point in the retention window. See
    [PostgreSQL](../infrastructure/storage/postgres.md#backups).

BGP { #bgp }
:   Border Gateway Protocol. Used here to announce LoadBalancer VIPs from
    the nodes and the NAS to the UDM.

CiliumNetworkPolicy { #ciliumnetworkpolicy }
:   The Cilium resource that limits what a pod may send (egress) or receive
    (ingress). Once one selects a pod, everything it doesn't allow in that
    direction is dropped. See [Network Policies](../infrastructure/networking/network-policies.md).

cluster-apps { #cluster-apps }
:   The top-level Flux Kustomization, which applies everything under
    `kubernetes/apps` and patches cluster-wide defaults onto every
    Kustomization and HelmRelease below it.

cluster-settings { #cluster-settings }
:   The ConfigMap in every namespace that Flux substitutes `${VAR}`
    variables from, such as `${DOMAIN_APP}`. It comes from the
    `cluster-settings` component.

CNI { #cni }
:   Container Network Interface, the plugin that gives pods their network.
    Here that is Cilium.

CNPG { #cnpg }
:   [CloudNative-PG](https://cloudnative-pg.io), the PostgreSQL operator.

component { #component }
:   A reusable Kustomize component under `kubernetes/components`, which an
    app pulls in from its `ks.yaml`: a PostgreSQL cluster, a backed-up PVC, a
    gateway login.

CRD { #crd }
:   CustomResourceDefinition. It adds a new resource kind to the Kubernetes
    API, such as a Flux `HelmRelease` or a CNPG `Cluster`.

CSI { #csi }
:   Container Storage Interface, the plugin API that storage drivers such as
    Ceph's implement to provision, attach and snapshot volumes.

dataset { #dataset }
:   A ZFS filesystem inside the pool, with its own ACLs, snapshots and limits.
    The NAS has one per kind of data: see
    [NAS Datasets](../infrastructure/storage/nas.md).

DNS-01 { #dns-01 }
:   The ACME challenge that proves control of a domain with a TXT record.
    cert-manager writes it through Cloudflare, so nothing has to be reachable
    from the internet.

doco-cd { #doco-cd }
:   The tool that deploys the NAS's Docker Compose stacks from this
    repository: GitOps for the NAS. Upstream:
    [kimdre/doco-cd](https://github.com/kimdre/doco-cd).

DRA { #dra }
:   Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses
    to hand iGPUs to pods.

Dragonfly { #dragonfly }
:   A Redis-compatible in-memory store. An app gets its own from the
    `database/dragonfly` component. Upstream:
    [dragonflydb.io](https://www.dragonflydb.io).

DSR { #dsr }
:   Direct Server Return. Cilium's load-balancing mode, where replies go
    straight from the backend to the client.

ECMP { #ecmp }
:   Equal-Cost Multi-Path routing. The UDM spreads traffic for a VIP across
    every node that announces it.

Envoy Gateway { #envoy-gateway }
:   The Gateway API implementation behind the cluster's two gateways,
    `envoy-internal` and `envoy-external`. It also runs the Pocket ID login of
    the `gateway-oidc` component. Upstream:
    [gateway.envoyproxy.io](https://gateway.envoyproxy.io).

ExternalSecret { #externalsecret }
:   The External Secrets resource that creates a Kubernetes Secret from
    1Password items. It reads them through the `onepassword`
    ClusterSecretStore, which points at 1Password Connect.

flate { #flate }
:   A tool that renders a Flux Kustomization locally, with components and
    substitutions, exactly as Flux would. Upstream:
    [home-operations/flate](https://github.com/home-operations/flate).

Flux Operator { #flux-operator }
:   The operator that installs and upgrades Flux itself, from a
    FluxInstance. Upstream: [fluxoperator.dev](https://fluxoperator.dev).

FluxInstance { #fluxinstance }
:   The resource the Flux Operator reads: which Flux version runs, and the
    repository, branch and path it syncs from.

FQDN { #fqdn }
:   Fully qualified domain name, a full hostname such as `api.github.com`. A
    `toFQDNs` rule allows egress to the addresses a name resolves to.

FRR { #frr }
:   [FRRouting](https://frrouting.org), the routing daemon that speaks BGP on
    the UDM and, in a container, on the NAS.

Garage { #garage }
:   The S3-compatible object store on the NAS, in the `03-garage` stack, where
    CNPG keeps its PostgreSQL backups. Upstream:
    [garagehq.deuxfleurs.fr](https://garagehq.deuxfleurs.fr).

Gateway API { #gateway-api }
:   The Kubernetes API for routing traffic into the cluster, which Envoy
    Gateway implements. There are two gateways: `envoy-internal` for the LAN
    and `envoy-external` for the internet.

GitOps { #gitops }
:   Running infrastructure from what is in Git: a merge to `main` is the
    deploy, and controllers (Flux, doco-cd) make the cluster and the NAS match
    the repository.

HelmRelease { #helmrelease }
:   The Flux resource that installs and upgrades a Helm chart, with its
    values. Its chart comes from an `OCIRepository`.

Hermes { #hermes }
:   The always-on ops agent in the `ai` namespace, with chat, scheduled jobs
    and a shell, on LiteLLM's models and MCP servers. See
    [AI](../platforms/kubernetes/ai.md#hermes).

HTTPRoute { #httproute }
:   The Gateway API resource that sends a hostname to an app's Service,
    through one of the gateways. Each app keeps it in its own
    `httproute.yaml`.

Hubble { #hubble }
:   Cilium's flow observer, which sees every connection and every drop on
    each node. The `just k8s cilium` recipes and the policy drop alerts read
    it.

KEDA { #keda }
:   Kubernetes Event-driven Autoscaling. It scales an app to zero when idle
    (the `keda/http-scaler` component), or while the NAS is down
    (`keda/nfs-scaler`, `keda/smb-scaler`). Upstream: [keda.sh](https://keda.sh).

konflate { #konflate }
:   A Flux PR previewer that posts rendered diffs as comments and status checks.

kopia { #kopia }
:   The deduplicating, encrypted backup tool kopiur runs for every app volume.
    Its repository is on the NAS. Upstream: [kopia.io](https://kopia.io).

Kopiur { #kopiur }
:   A Kopia-based PVC backup operator that also restores a PVC when it is
    created. Upstream:
    [home-operations/kopiur](https://github.com/home-operations/kopiur).

Kustomization { #kustomization }
:   A Flux `Kustomization` (a `ks.yaml`) applies a path from the repository,
    with its dependencies, substitutions and components. Not to be confused
    with a Kustomize `kustomization.yaml`, which lists the manifests in a
    folder; the Flux Kustomization's path points at one.

LACP { #lacp }
:   Link Aggregation Control Protocol (802.3ad), which bonds two links into
    one. The nodes and the NAS bond their two 10 GbE ports this way, as
    `bond-storage`.

LiteLLM { #litellm }
:   The gateway every model and MCP call goes through; apps hold a LiteLLM
    key, never a provider key. Upstream:
    [BerriAI/litellm](https://github.com/BerriAI/litellm).

llama.cpp { #llama-cpp }
:   The inference server that runs the models on the NAS's GPU, as the
    `10-llama` Compose stack. Upstream:
    [llama.cpp](https://github.com/ggml-org/llama.cpp).

Mapall { #mapall }
:   A TrueNAS NFS export setting that maps every client user to one NAS user,
    `kubernetes` for the cluster's exports. Maproot maps only root.

MCP { #mcp }
:   Model Context Protocol, the protocol through which an LLM agent calls
    tools. The cluster's MCP servers sit behind LiteLLM.

mgr { #mgr }
:   The Ceph manager, which runs the dashboard and the Prometheus metrics
    modules next to the mons. Two run: one active, one on standby.

mmap { #mmap }
:   Mapping a file into memory instead of reading it in. llama.cpp can load a
    model that way, but on the NAS that once panicked the kernel, so its presets
    set `load-mode = none`.

mon { #mon }
:   A Ceph monitor, which keeps the cluster map and decides what is healthy.
    Three run, and Ceph needs a majority of them.

MTU { #mtu }
:   Maximum Transmission Unit, the largest packet a link carries. The
    storage network uses 9000 (jumbo frames), the other networks 1500.

NFS { #nfs }
:   Network File System, the protocol the cluster mounts most NAS datasets
    over, on the storage network.

NUT { #nut }
:   [Network UPS Tools](https://networkupstools.org), the protocol the two
    UPSes serve their status over. `nut-exporter` turns it into metrics.

NVMe { #nvme }
:   The interface of fast SSDs on the PCIe bus. Every node's system disk and
    Ceph drive is one, as are the NAS's special vdev and boot disk.

OCI { #oci }
:   Open Container Initiative, the standard for container images and the
    registries that serve them. Helm charts are pulled from OCI registries too,
    through an `OCIRepository`.

OCIRepository { #ocirepository }
:   The Flux resource that pulls a Helm chart from an OCI registry and pins
    its version. Each app keeps it in its own `ocirepository.yaml`.

OIDC { #oidc }
:   OpenID Connect, the login protocol on top of OAuth 2.0. Pocket ID is the
    provider; apps use it natively or through Envoy Gateway's OIDC filter
    (the `gateway-oidc` component).

OOM { #oom }
:   Out Of Memory. The kernel kills a container that goes over its memory
    limit (an OOM kill), which the `OomKilled` alert reports.

OSD { #osd }
:   Object Storage Daemon, the Ceph process that stores data on one drive.
    Each node gives one NVMe drive to Ceph, so there is one OSD per node.

passkey { #passkey }
:   A WebAuthn credential kept on a device or in a password manager, used
    instead of a password. The only way to sign in to Pocket ID.

PDB { #pdb }
:   PodDisruptionBudget: how many of an app's pods a node drain may evict at
    once. A single-instance database runs without one, or it would block every
    drain.

Pocket ID { #pocket-id }
:   The identity provider, which signs people in with passkeys; apps sign in
    through it over OIDC. Upstream: [pocket-id.org](https://pocket-id.org).

Pod Security Standards { #pod-security-standards }
:   The Kubernetes levels `privileged`, `baseline` and `restricted` (PSS) that
    limit what a pod may ask of its host. Each namespace's level is set by
    labels on its Namespace.

PrometheusRule { #prometheusrule }
:   The resource that holds Prometheus alert and recording rules. Prometheus
    loads every one in the cluster, with no selector labels.

prompt injection { #prompt-injection }
:   Instructions hidden in text a model reads, such as a web page or a
    repository, that steer what it does next. See
    [AI](../platforms/kubernetes/ai.md#prompt-injection).

Pushover { #pushover }
:   The notification service that delivers alerts to a phone. Alertmanager
    sends to it at high priority. Upstream: [pushover.net](https://pushover.net).

PushSecret { #pushsecret }
:   The External Secrets resource that writes a Kubernetes Secret into
    1Password, the reverse of an ExternalSecret. The gateways' TLS
    certificates are kept in 1Password this way.

PV { #pv }
:   PersistentVolume, the volume itself, which a PVC binds to. A
    StorageClass creates one per PVC; a static PV, such as an SMB share, is
    written by hand.

PVC { #pvc }
:   PersistentVolumeClaim, an app's request for a volume. Most are backed by
    the `ceph-block` StorageClass and backed up by Kopiur.

RBD { #rbd }
:   RADOS Block Device, Ceph's block storage. It backs the `ceph-block`
    StorageClass.

Reloader { #reloader }
:   Restarts a workload when a Secret or ConfigMap it uses changes, so a
    rotated credential takes effect without a manual restart.

Renovate { #renovate }
:   The bot that opens a pull request for every new version of a chart,
    image, GitHub Action or tool the repository pins. Upstream:
    [docs.renovatebot.com](https://docs.renovatebot.com).

restic { #restic }
:   The encrypted backup tool TrueNAS's cloud backup tasks run to copy datasets
    to B2. Upstream: [restic.net](https://restic.net).

S3 { #s3 }
:   Amazon's object storage API, which many other stores speak too. Garage
    serves it on the NAS, and CNPG writes its backups through it.

schematic { #schematic }
:   A Talos [Image Factory](https://factory.talos.dev) definition (system
    extensions and kernel arguments). Its content hash selects the installer
    image.

SecurityPolicy { #securitypolicy }
:   Envoy Gateway's resource that adds authentication to a route. The
    `gateway-oidc` component uses one to put a Pocket ID login in front of an
    HTTPRoute.

SFP { #sfp }
:   Small form-factor pluggable, a port that takes a fibre or copper module;
    SFP+ is its 10 GbE version. Each node and the NAS bond two of
    them into the storage network.

SMB { #smb }
:   Server Message Block, the Windows file-sharing protocol. People reach the
    NAS's shares over it, and Paperless mounts `Documents` through it.

special vdev { #special-vdev }
:   A ZFS vdev that holds a pool's metadata on faster disks. The NAS's
    data pool has a mirrored pair of NVMe drives as its special vdev.

Spegel { #spegel }
:   A peer-to-peer image mirror: a node pulls an image from another node that
    has it, before going to the registry. Upstream: [spegel.dev](https://spegel.dev).

StorageClass { #storageclass }
:   The Kubernetes resource that says how a PVC's volume is made: `ceph-block`
    (the default), `openebs-hostpath` or `nfs`. See
    [Storage](../infrastructure/storage/index.md).

Talos { #talos }
:   Talos Linux, the operating system on every node: immutable, with no shell
    or SSH, and configured only through its API (`talosctl`). Upstream:
    [talos.dev](https://www.talos.dev).

Traefik { #traefik }
:   The reverse proxy in front of every Compose stack on the NAS. It holds the
    `*.vwn.app` wildcard certificate. Upstream: [traefik.io](https://traefik.io).

tuppr { #tuppr }
:   The controller that upgrades Talos and Kubernetes on the nodes. Upstream:
    [home-operations/tuppr](https://github.com/home-operations/tuppr).

UDM { #udm }
:   UniFi Dream Machine (Pro Max), the router and firewall.

UPS { #ups }
:   Uninterruptible power supply. Two UniFi UPSes keep the rack running
    through a power cut, and report their state over NUT.

VictoriaLogs { #victorialogs }
:   The cluster's log store. fluent-bit ships every container's log to it, and
    the NAS sends its syslog. vmalert runs the log alert rules against it.
    Upstream: [victoriametrics.com](https://docs.victoriametrics.com/victorialogs/).

VIP { #vip }
:   Virtual IP. An address announced over BGP rather than bound to one host.

virtual key { #virtual-key }
:   A LiteLLM API key with its own list of models, MCP servers (through its
    team) and budget. Every client gets one as a `LiteLLMVirtualKey`; none gets
    a provider's key. See [AI](../platforms/kubernetes/ai.md#keys-and-teams).

VLAN { #vlan }
:   Virtual LAN, a network kept apart from the others on the same switches.
    There are ten, from SkyNet (10) for the household to Storage (200) for
    Ceph and the NAS mounts.

VolumeSnapshot { #volumesnapshot }
:   A point-in-time copy of a volume, made by its CSI driver through a
    VolumeSnapshotClass. Any CSI driver that supports snapshots can make one;
    here only Ceph has a class, `ceph-block-snapshot`, which kopiur backs up
    from so a backup sees a consistent volume.

WAL { #wal }
:   Write-Ahead Log, PostgreSQL's change log. CNPG archives it next to the base backups,
    in Garage on the NAS, for point-in-time recovery.

yamllint { #yamllint }
:   The YAML linter the pre-commit hook runs with `.yamllint.yaml`. CI doesn't
    run it. Upstream: [yamllint](https://github.com/adrienverge/yamllint).

ZFS { #zfs }
:   The filesystem and volume manager of the NAS, which pools its disks,
    snapshots its datasets and checks every block it reads.

Zot { #zot }
:   The read-only pull-through cache for container images on the NAS. The
    nodes try Spegel first, then Zot, then the upstream registry. Upstream:
    [zotregistry.dev](https://zotregistry.dev).
