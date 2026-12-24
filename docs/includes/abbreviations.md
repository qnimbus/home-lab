<!-- Generated from docs/content/reference/glossary.md by `just docs glossary`: don't edit. -->

*[1Password Connect]: The API server in the cluster through which External Secrets reads the homelab vault.
*[1Password Connects]: The API server in the cluster through which External Secrets reads the homelab vault.
*[ACL]: Access control list: who may read or change a file or folder.
*[ACLs]: Access control list: who may read or change a file or folder.
*[ACME]: The protocol Let's Encrypt issues certificates over.
*[ACMEs]: The protocol Let's Encrypt issues certificates over.
*[admission policy]: A ValidatingAdmissionPolicy: a rule the API server checks on every request, before anything is stored.
*[admission policys]: A ValidatingAdmissionPolicy: a rule the API server checks on every request, before anything is stored.
*[Alertmanager]: Receives the alerts from Prometheus and vmalert, groups them, mutes the ones a silence or a firing critical covers, and sends the rest to Pushover.
*[Alertmanagers]: Receives the alerts from Prometheus and vmalert, groups them, mutes the ones a silence or a firing critical covers, and sends the rest to Pushover.
*[app-template]: The bjw-s Helm chart almost every app is deployed with.
*[app-templates]: The bjw-s Helm chart almost every app is deployed with.
*[ASN]: Autonomous System Number, the identifier of a BGP speaker.
*[ASNs]: Autonomous System Number, the identifier of a BGP speaker.
*[B2]: Backblaze B2, the object storage the NAS copies its backups to, off-site.
*[B2s]: Backblaze B2, the object storage the NAS copies its backups to, off-site.
*[Barman]: The PostgreSQL backup tool CNPG uses, through its Barman Cloud plugin, to write base backups and WAL to Garage.
*[Barmans]: The PostgreSQL backup tool CNPG uses, through its Barman Cloud plugin, to write base backups and WAL to Garage.
*[base backup]: A full physical copy of a PostgreSQL cluster.
*[base backups]: A full physical copy of a PostgreSQL cluster.
*[BGP]: Border Gateway Protocol.
*[BGPs]: Border Gateway Protocol.
*[CiliumNetworkPolicy]: The Cilium resource that limits what a pod may send (egress) or receive (ingress).
*[CiliumNetworkPolicys]: The Cilium resource that limits what a pod may send (egress) or receive (ingress).
*[cluster-apps]: The top-level Flux Kustomization, which applies everything under kubernetes/apps and patches cluster-wide defaults onto every Kustomization and HelmRelease below it.
*[cluster-appses]: The top-level Flux Kustomization, which applies everything under kubernetes/apps and patches cluster-wide defaults onto every Kustomization and HelmRelease below it.
*[cluster-settings]: The ConfigMap in every namespace that Flux substitutes ${VAR} variables from, such as ${DOMAIN_APP}.
*[cluster-settingses]: The ConfigMap in every namespace that Flux substitutes ${VAR} variables from, such as ${DOMAIN_APP}.
*[CNI]: Container Network Interface, the plugin that gives pods their network.
*[CNIs]: Container Network Interface, the plugin that gives pods their network.
*[CNPG]: CloudNative-PG, the PostgreSQL operator.
*[CNPGs]: CloudNative-PG, the PostgreSQL operator.
*[component]: A reusable Kustomize component under kubernetes/components, which an app pulls in from its ks.yaml: a PostgreSQL cluster, a backed-up PVC, a gateway login.
*[components]: A reusable Kustomize component under kubernetes/components, which an app pulls in from its ks.yaml: a PostgreSQL cluster, a backed-up PVC, a gateway login.
*[CRD]: CustomResourceDefinition.
*[CRDs]: CustomResourceDefinition.
*[CSI]: Container Storage Interface, the plugin API that storage drivers such as Ceph's implement to provision, attach and snapshot volumes.
*[CSIs]: Container Storage Interface, the plugin API that storage drivers such as Ceph's implement to provision, attach and snapshot volumes.
*[dataset]: A ZFS filesystem inside the pool, with its own ACLs, snapshots and limits.
*[datasets]: A ZFS filesystem inside the pool, with its own ACLs, snapshots and limits.
*[DNS-01]: The ACME challenge that proves control of a domain with a TXT record.
*[DNS-01s]: The ACME challenge that proves control of a domain with a TXT record.
*[doco-cd]: The tool that deploys the NAS's Docker Compose stacks from this repository: GitOps for the NAS.
*[doco-cds]: The tool that deploys the NAS's Docker Compose stacks from this repository: GitOps for the NAS.
*[DRA]: Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses to hand iGPUs to pods.
*[DRAs]: Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses to hand iGPUs to pods.
*[Dragonfly]: A Redis-compatible in-memory store.
*[Dragonflys]: A Redis-compatible in-memory store.
*[DSR]: Direct Server Return.
*[DSRs]: Direct Server Return.
*[ECMP]: Equal-Cost Multi-Path routing.
*[ECMPs]: Equal-Cost Multi-Path routing.
*[Envoy Gateway]: The Gateway API implementation behind the cluster's two gateways, envoy-internal and envoy-external.
*[Envoy Gateways]: The Gateway API implementation behind the cluster's two gateways, envoy-internal and envoy-external.
*[ExternalSecret]: The External Secrets resource that creates a Kubernetes Secret from 1Password items.
*[ExternalSecrets]: The External Secrets resource that creates a Kubernetes Secret from 1Password items.
*[flate]: A tool that renders a Flux Kustomization locally, with components and substitutions, exactly as Flux would.
*[flates]: A tool that renders a Flux Kustomization locally, with components and substitutions, exactly as Flux would.
*[Flux Operator]: The operator that installs and upgrades Flux itself, from a FluxInstance.
*[Flux Operators]: The operator that installs and upgrades Flux itself, from a FluxInstance.
*[FluxInstance]: The resource the Flux Operator reads: which Flux version runs, and the repository, branch and path it syncs from.
*[FluxInstances]: The resource the Flux Operator reads: which Flux version runs, and the repository, branch and path it syncs from.
*[FQDN]: Fully qualified domain name, a full hostname such as api.github.com.
*[FQDNs]: Fully qualified domain name, a full hostname such as api.github.com.
*[FRR]: FRRouting, the routing daemon that speaks BGP on the UDM and, in a container, on the NAS.
*[FRRs]: FRRouting, the routing daemon that speaks BGP on the UDM and, in a container, on the NAS.
*[Garage]: The S3-compatible object store on the NAS, in the 03-garage stack, where CNPG keeps its PostgreSQL backups.
*[Garages]: The S3-compatible object store on the NAS, in the 03-garage stack, where CNPG keeps its PostgreSQL backups.
*[Gateway API]: The Kubernetes API for routing traffic into the cluster, which Envoy Gateway implements.
*[Gateway APIs]: The Kubernetes API for routing traffic into the cluster, which Envoy Gateway implements.
*[GitOps]: Running infrastructure from what is in Git: a merge to main is the deploy, and controllers (Flux, doco-cd) make the cluster and the NAS match the repository.
*[GitOpses]: Running infrastructure from what is in Git: a merge to main is the deploy, and controllers (Flux, doco-cd) make the cluster and the NAS match the repository.
*[HelmRelease]: The Flux resource that installs and upgrades a Helm chart, with its values.
*[HelmReleases]: The Flux resource that installs and upgrades a Helm chart, with its values.
*[Hermes]: The always-on ops agent in the ai namespace, with chat, scheduled jobs and a shell, on LiteLLM's models and MCP servers.
*[Hermeses]: The always-on ops agent in the ai namespace, with chat, scheduled jobs and a shell, on LiteLLM's models and MCP servers.
*[HTTPRoute]: The Gateway API resource that sends a hostname to an app's Service, through one of the gateways.
*[HTTPRoutes]: The Gateway API resource that sends a hostname to an app's Service, through one of the gateways.
*[Hubble]: Cilium's flow observer, which sees every connection and every drop on each node.
*[Hubbles]: Cilium's flow observer, which sees every connection and every drop on each node.
*[KEDA]: Kubernetes Event-driven Autoscaling.
*[KEDAs]: Kubernetes Event-driven Autoscaling.
*[konflate]: A Flux PR previewer that posts rendered diffs as comments and status checks.
*[konflates]: A Flux PR previewer that posts rendered diffs as comments and status checks.
*[kopia]: The deduplicating, encrypted backup tool kopiur runs for every app volume.
*[kopias]: The deduplicating, encrypted backup tool kopiur runs for every app volume.
*[Kopiur]: A Kopia-based PVC backup operator that also restores a PVC when it is created.
*[Kopiurs]: A Kopia-based PVC backup operator that also restores a PVC when it is created.
*[Kustomization]: A Flux Kustomization (a ks.yaml) applies a path from the repository, with its dependencies, substitutions and components.
*[Kustomizations]: A Flux Kustomization (a ks.yaml) applies a path from the repository, with its dependencies, substitutions and components.
*[LACP]: Link Aggregation Control Protocol (802.3ad), which bonds two links into one.
*[LACPs]: Link Aggregation Control Protocol (802.3ad), which bonds two links into one.
*[LiteLLM]: The gateway every model and MCP call goes through; apps hold a LiteLLM key, never a provider key.
*[LiteLLMs]: The gateway every model and MCP call goes through; apps hold a LiteLLM key, never a provider key.
*[llama.cpp]: The inference server that runs the models on the NAS's GPU, as the 10-llama Compose stack.
*[llama.cpps]: The inference server that runs the models on the NAS's GPU, as the 10-llama Compose stack.
*[Mapall]: A TrueNAS NFS export setting that maps every client user to one NAS user, kubernetes for the cluster's exports.
*[Mapalls]: A TrueNAS NFS export setting that maps every client user to one NAS user, kubernetes for the cluster's exports.
*[MCP]: Model Context Protocol, the protocol through which an LLM agent calls tools.
*[MCPs]: Model Context Protocol, the protocol through which an LLM agent calls tools.
*[mgr]: The Ceph manager, which runs the dashboard and the Prometheus metrics modules next to the mons.
*[mgrs]: The Ceph manager, which runs the dashboard and the Prometheus metrics modules next to the mons.
*[mmap]: Mapping a file into memory instead of reading it in.
*[mmaps]: Mapping a file into memory instead of reading it in.
*[mon]: A Ceph monitor, which keeps the cluster map and decides what is healthy.
*[mons]: A Ceph monitor, which keeps the cluster map and decides what is healthy.
*[MTU]: Maximum Transmission Unit, the largest packet a link carries.
*[MTUs]: Maximum Transmission Unit, the largest packet a link carries.
*[NFS]: Network File System, the protocol the cluster mounts most NAS datasets over, on the storage network.
*[NFSes]: Network File System, the protocol the cluster mounts most NAS datasets over, on the storage network.
*[NUT]: Network UPS Tools, the protocol the two UPSes serve their status over.
*[NUTs]: Network UPS Tools, the protocol the two UPSes serve their status over.
*[NVMe]: The interface of fast SSDs on the PCIe bus.
*[NVMes]: The interface of fast SSDs on the PCIe bus.
*[OCI]: Open Container Initiative, the standard for container images and the registries that serve them.
*[OCIs]: Open Container Initiative, the standard for container images and the registries that serve them.
*[OCIRepository]: The Flux resource that pulls a Helm chart from an OCI registry and pins its version.
*[OCIRepositorys]: The Flux resource that pulls a Helm chart from an OCI registry and pins its version.
*[OIDC]: OpenID Connect, the login protocol on top of OAuth 2.0.
*[OIDCs]: OpenID Connect, the login protocol on top of OAuth 2.0.
*[OOM]: Out Of Memory.
*[OOMs]: Out Of Memory.
*[OSD]: Object Storage Daemon, the Ceph process that stores data on one drive.
*[OSDs]: Object Storage Daemon, the Ceph process that stores data on one drive.
*[passkey]: A WebAuthn credential kept on a device or in a password manager, used instead of a password.
*[passkeys]: A WebAuthn credential kept on a device or in a password manager, used instead of a password.
*[PDB]: PodDisruptionBudget: how many of an app's pods a node drain may evict at once.
*[PDBs]: PodDisruptionBudget: how many of an app's pods a node drain may evict at once.
*[Pocket ID]: The identity provider, which signs people in with passkeys; apps sign in through it over OIDC.
*[Pocket IDs]: The identity provider, which signs people in with passkeys; apps sign in through it over OIDC.
*[Pod Security Standards]: The Kubernetes levels privileged, baseline and restricted (PSS) that limit what a pod may ask of its host.
*[Pod Security Standardses]: The Kubernetes levels privileged, baseline and restricted (PSS) that limit what a pod may ask of its host.
*[PrometheusRule]: The resource that holds Prometheus alert and recording rules.
*[PrometheusRules]: The resource that holds Prometheus alert and recording rules.
*[prompt injection]: Instructions hidden in text a model reads, such as a web page or a repository, that steer what it does next.
*[prompt injections]: Instructions hidden in text a model reads, such as a web page or a repository, that steer what it does next.
*[Pushover]: The notification service that delivers alerts to a phone.
*[Pushovers]: The notification service that delivers alerts to a phone.
*[PushSecret]: The External Secrets resource that writes a Kubernetes Secret into 1Password, the reverse of an ExternalSecret.
*[PushSecrets]: The External Secrets resource that writes a Kubernetes Secret into 1Password, the reverse of an ExternalSecret.
*[PV]: PersistentVolume, the volume itself, which a PVC binds to.
*[PVs]: PersistentVolume, the volume itself, which a PVC binds to.
*[PVC]: PersistentVolumeClaim, an app's request for a volume.
*[PVCs]: PersistentVolumeClaim, an app's request for a volume.
*[RBD]: RADOS Block Device, Ceph's block storage.
*[RBDs]: RADOS Block Device, Ceph's block storage.
*[Reloader]: Restarts a workload when a Secret or ConfigMap it uses changes, so a rotated credential takes effect without a manual restart.
*[Reloaders]: Restarts a workload when a Secret or ConfigMap it uses changes, so a rotated credential takes effect without a manual restart.
*[Renovate]: The bot that opens a pull request for every new version of a chart, image, GitHub Action or tool the repository pins.
*[Renovates]: The bot that opens a pull request for every new version of a chart, image, GitHub Action or tool the repository pins.
*[restic]: The encrypted backup tool TrueNAS's cloud backup tasks run to copy datasets to B2.
*[restics]: The encrypted backup tool TrueNAS's cloud backup tasks run to copy datasets to B2.
*[S3]: Amazon's object storage API, which many other stores speak too.
*[S3s]: Amazon's object storage API, which many other stores speak too.
*[schematic]: A Talos Image Factory definition (system extensions and kernel arguments).
*[schematics]: A Talos Image Factory definition (system extensions and kernel arguments).
*[SecurityPolicy]: Envoy Gateway's resource that adds authentication to a route.
*[SecurityPolicys]: Envoy Gateway's resource that adds authentication to a route.
*[SFP]: Small form-factor pluggable, a port that takes a fibre or copper module; SFP+ is its 10 GbE version.
*[SFPs]: Small form-factor pluggable, a port that takes a fibre or copper module; SFP+ is its 10 GbE version.
*[SMB]: Server Message Block, the Windows file-sharing protocol.
*[SMBs]: Server Message Block, the Windows file-sharing protocol.
*[special vdev]: A ZFS vdev that holds a pool's metadata on faster disks.
*[special vdevs]: A ZFS vdev that holds a pool's metadata on faster disks.
*[Spegel]: A peer-to-peer image mirror: a node pulls an image from another node that has it, before going to the registry.
*[Spegels]: A peer-to-peer image mirror: a node pulls an image from another node that has it, before going to the registry.
*[StorageClass]: The Kubernetes resource that says how a PVC's volume is made: ceph-block (the default), openebs-hostpath or nfs.
*[StorageClasses]: The Kubernetes resource that says how a PVC's volume is made: ceph-block (the default), openebs-hostpath or nfs.
*[Talos]: Talos Linux, the operating system on every node: immutable, with no shell or SSH, and configured only through its API (talosctl).
*[Taloses]: Talos Linux, the operating system on every node: immutable, with no shell or SSH, and configured only through its API (talosctl).
*[Traefik]: The reverse proxy in front of every Compose stack on the NAS.
*[Traefiks]: The reverse proxy in front of every Compose stack on the NAS.
*[tuppr]: The controller that upgrades Talos and Kubernetes on the nodes.
*[tupprs]: The controller that upgrades Talos and Kubernetes on the nodes.
*[UDM]: UniFi Dream Machine (Pro Max), the router and firewall.
*[UDMs]: UniFi Dream Machine (Pro Max), the router and firewall.
*[UPS]: Uninterruptible power supply.
*[UPSes]: Uninterruptible power supply.
*[VictoriaLogs]: The cluster's log store.
*[VictoriaLogses]: The cluster's log store.
*[VIP]: Virtual IP.
*[VIPs]: Virtual IP.
*[virtual key]: A LiteLLM API key with its own list of models, MCP servers (through its team) and budget.
*[virtual keys]: A LiteLLM API key with its own list of models, MCP servers (through its team) and budget.
*[VLAN]: Virtual LAN, a network kept apart from the others on the same switches.
*[VLANs]: Virtual LAN, a network kept apart from the others on the same switches.
*[VolumeSnapshot]: A point-in-time copy of a volume, made by its CSI driver through a VolumeSnapshotClass.
*[VolumeSnapshots]: A point-in-time copy of a volume, made by its CSI driver through a VolumeSnapshotClass.
*[WAL]: Write-Ahead Log, PostgreSQL's change log.
*[WALs]: Write-Ahead Log, PostgreSQL's change log.
*[yamllint]: The YAML linter the pre-commit hook runs with .yamllint.yaml.
*[yamllints]: The YAML linter the pre-commit hook runs with .yamllint.yaml.
*[ZFS]: The filesystem and volume manager of the NAS, which pools its disks, snapshots its datasets and checks every block it reads.
*[ZFSes]: The filesystem and volume manager of the NAS, which pools its disks, snapshots its datasets and checks every block it reads.
*[Zot]: The read-only pull-through cache for container images on the NAS.
*[Zots]: The read-only pull-through cache for container images on the NAS.
