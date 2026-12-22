---
description: Terms and acronyms used in these docs
---

# Glossary

Each term below is marked wherever it appears in the prose of this site: its
first use on a page links here, and every use shows the first sentence of its
definition as a tooltip. Terms match exactly, case included, and not inside
code.

Adding a term: write it with its slug as anchor, `Term { #term }`, make its
first sentence stand on its own, and run
[`just docs glossary`](just-recipes.md#just-docs) to regenerate the tooltips.

app-template { #app-template }
:   The [bjw-s Helm chart](https://bjw-s-labs.github.io/helm-charts/docs/app-template/)
    almost every app is deployed with.

ASN { #asn }
:   Autonomous System Number, the identifier of a BGP speaker. The UDM is
    64513, Cilium 64514 and the NAS 64515.

BGP { #bgp }
:   Border Gateway Protocol. Used here to announce LoadBalancer VIPs from
    the nodes and the NAS to the UDM.

CNI { #cni }
:   Container Network Interface, the plugin that gives pods their network.
    Here that is Cilium.

CNPG { #cnpg }
:   [CloudNative-PG](https://cloudnative-pg.io), the PostgreSQL operator.

CRD { #crd }
:   CustomResourceDefinition. It adds a new resource kind to the Kubernetes
    API, such as a Flux `HelmRelease` or a CNPG `Cluster`.

CSI { #csi }
:   Container Storage Interface, the plugin API that storage drivers such as
    Ceph's implement to provision, attach and snapshot volumes.

DRA { #dra }
:   Dynamic Resource Allocation, the Kubernetes API the Intel GPU driver uses
    to hand iGPUs to pods.

DSR { #dsr }
:   Direct Server Return. Cilium's load-balancing mode, where replies go
    straight from the backend to the client.

ECMP { #ecmp }
:   Equal-Cost Multi-Path routing. The UDM spreads traffic for a VIP across
    every node that announces it.

doco-cd { #doco-cd }
:   [Docker Compose continuous deployment](https://github.com/kimdre/doco-cd).
    It is GitOps for the NAS stacks.

flate { #flate }
:   [home-operations/flate](https://github.com/home-operations/flate). It
    renders a Flux Kustomization locally, with components and substitutions,
    exactly as Flux would.

FRR { #frr }
:   [FRRouting](https://frrouting.org), the routing daemon that speaks BGP on
    the UDM and, in a container, on the NAS.

Kopiur { #kopiur }
:   [home-operations/kopiur](https://github.com/home-operations/kopiur), a
    Kopia-based PVC backup operator with volume-populator restores.

konflate { #konflate }
:   A Flux PR previewer that posts rendered diffs as comments and status checks.

NUT { #nut }
:   [Network UPS Tools](https://networkupstools.org). The UPS serves its
    status over NUT, and `nut-exporter` turns it into metrics.

OCI { #oci }
:   Open Container Initiative, the standard for container images and the
    registries that serve them, such as Zot and Spegel.

OIDC { #oidc }
:   OpenID Connect, the login protocol on top of OAuth 2.0. Pocket ID is the
    provider; apps use it natively or through Envoy Gateway's OIDC filter
    (the `gateway-oidc` component).

OOM { #oom }
:   Out Of Memory. The kernel kills a container that goes over its memory
    limit (an OOM kill), which the `OomKilled` alert reports.

OSD { #osd }
:   Object Storage Daemon. One Ceph OSD runs per Micron NVMe drive.

PVC { #pvc }
:   PersistentVolumeClaim, an app's request for a volume. Most are backed by
    the `ceph-block` StorageClass and backed up by Kopiur.

RBD { #rbd }
:   RADOS Block Device, Ceph's block storage. It backs the `ceph-block`
    StorageClass.

schematic { #schematic }
:   A Talos [Image Factory](https://factory.talos.dev) definition (system
    extensions and kernel arguments). Its content hash selects the installer
    image.

tuppr { #tuppr }
:   [home-operations/tuppr](https://github.com/home-operations/tuppr), the
    Talos and Kubernetes upgrade controller.

UDM { #udm }
:   UniFi Dream Machine (Pro Max), the router and firewall.

VIP { #vip }
:   Virtual IP. An address announced over BGP rather than bound to one host.

WAL { #wal }
:   Write-Ahead Log, PostgreSQL's change log. CNPG archives it next to the base backups,
    in Garage on the NAS, for point-in-time recovery.
