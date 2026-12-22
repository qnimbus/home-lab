<!-- Generated from docs/content/reference/glossary.md by `just docs glossary`: don't edit. -->

*[app-template]: The bjw-s Helm chart almost every app is deployed with.
*[app-templates]: The bjw-s Helm chart almost every app is deployed with.
*[ASN]: Autonomous System Number, the identifier of a BGP speaker.
*[ASNs]: Autonomous System Number, the identifier of a BGP speaker.
*[BGP]: Border Gateway Protocol.
*[BGPs]: Border Gateway Protocol.
*[cluster-apps]: The top-level Flux Kustomization, which applies everything under kubernetes/apps and patches cluster-wide defaults onto every Kustomization and HelmRelease below it.
*[cluster-settings]: The ConfigMap in every namespace that Flux substitutes ${VAR} variables from, such as ${DOMAIN_APP}.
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
*[doco-cd]: The tool that deploys the NAS's Docker Compose stacks from this repository: GitOps for the NAS.
*[doco-cds]: The tool that deploys the NAS's Docker Compose stacks from this repository: GitOps for the NAS.
*[DRA]: Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses to hand iGPUs to pods.
*[DRAs]: Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses to hand iGPUs to pods.
*[DSR]: Direct Server Return.
*[DSRs]: Direct Server Return.
*[ECMP]: Equal-Cost Multi-Path routing.
*[ECMPs]: Equal-Cost Multi-Path routing.
*[flate]: A tool that renders a Flux Kustomization locally, with components and substitutions, exactly as Flux would.
*[flates]: A tool that renders a Flux Kustomization locally, with components and substitutions, exactly as Flux would.
*[FRR]: FRRouting, the routing daemon that speaks BGP on the UDM and, in a container, on the NAS.
*[FRRs]: FRRouting, the routing daemon that speaks BGP on the UDM and, in a container, on the NAS.
*[Garage]: The S3-compatible object store on the NAS, in the 03-garage stack, where CNPG keeps its PostgreSQL backups.
*[Garages]: The S3-compatible object store on the NAS, in the 03-garage stack, where CNPG keeps its PostgreSQL backups.
*[Gateway API]: The Kubernetes API for routing traffic into the cluster, which Envoy Gateway implements.
*[Gateway APIs]: The Kubernetes API for routing traffic into the cluster, which Envoy Gateway implements.
*[HelmRelease]: The Flux resource that installs and upgrades a Helm chart, with its values.
*[HelmReleases]: The Flux resource that installs and upgrades a Helm chart, with its values.
*[HTTPRoute]: The Gateway API resource that sends a hostname to an app's Service, through one of the gateways.
*[HTTPRoutes]: The Gateway API resource that sends a hostname to an app's Service, through one of the gateways.
*[konflate]: A Flux PR previewer that posts rendered diffs as comments and status checks.
*[konflates]: A Flux PR previewer that posts rendered diffs as comments and status checks.
*[Kopiur]: A Kopia-based PVC backup operator that also restores a PVC when it is created.
*[Kopiurs]: A Kopia-based PVC backup operator that also restores a PVC when it is created.
*[Kustomization]: A Flux Kustomization (a ks.yaml) applies a path from the repository, with its dependencies, substitutions and components.
*[Kustomizations]: A Flux Kustomization (a ks.yaml) applies a path from the repository, with its dependencies, substitutions and components.
*[LACP]: Link Aggregation Control Protocol (802.3ad), which bonds two links into one.
*[LACPs]: Link Aggregation Control Protocol (802.3ad), which bonds two links into one.
*[LiteLLM]: The gateway every model and MCP call goes through; apps hold a LiteLLM key, never a provider key.
*[LiteLLMs]: The gateway every model and MCP call goes through; apps hold a LiteLLM key, never a provider key.
*[MCP]: Model Context Protocol, the protocol through which an LLM agent calls tools.
*[MCPs]: Model Context Protocol, the protocol through which an LLM agent calls tools.
*[MTU]: Maximum Transmission Unit, the largest packet a link carries.
*[MTUs]: Maximum Transmission Unit, the largest packet a link carries.
*[NUT]: Network UPS Tools, the protocol the two UPSes serve their status over.
*[NUTs]: Network UPS Tools, the protocol the two UPSes serve their status over.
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
*[Pocket ID]: The identity provider, which signs people in with passkeys; apps sign in through it over OIDC.
*[Pocket IDs]: The identity provider, which signs people in with passkeys; apps sign in through it over OIDC.
*[Pod Security Standards]: The Kubernetes levels privileged, baseline and restricted (PSS) that limit what a pod may ask of its host.
*[PVC]: PersistentVolumeClaim, an app's request for a volume.
*[PVCs]: PersistentVolumeClaim, an app's request for a volume.
*[RBD]: RADOS Block Device, Ceph's block storage.
*[RBDs]: RADOS Block Device, Ceph's block storage.
*[schematic]: A Talos Image Factory definition (system extensions and kernel arguments).
*[schematics]: A Talos Image Factory definition (system extensions and kernel arguments).
*[special vdev]: A ZFS vdev that holds a pool's metadata on faster disks.
*[special vdevs]: A ZFS vdev that holds a pool's metadata on faster disks.
*[Spegel]: A peer-to-peer image mirror: a node pulls an image from another node that has it, before going to the registry.
*[Spegels]: A peer-to-peer image mirror: a node pulls an image from another node that has it, before going to the registry.
*[tuppr]: The controller that upgrades Talos and Kubernetes on the nodes.
*[tupprs]: The controller that upgrades Talos and Kubernetes on the nodes.
*[UDM]: UniFi Dream Machine (Pro Max), the router and firewall.
*[UDMs]: UniFi Dream Machine (Pro Max), the router and firewall.
*[VIP]: Virtual IP.
*[VIPs]: Virtual IP.
*[WAL]: Write-Ahead Log, PostgreSQL's change log.
*[WALs]: Write-Ahead Log, PostgreSQL's change log.
*[ZFS]: The filesystem and volume manager of the NAS, which pools its disks, snapshots its datasets and checks every block it reads.
