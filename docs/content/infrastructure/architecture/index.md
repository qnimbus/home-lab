---
description: How the cluster, the NAS and the repository fit together
icon: material/sitemap
---

# Architecture

The platform has two halves, both driven from this one Git repository:

- **The cluster**: five bare-metal nodes running [Talos Linux](https://www.talos.dev), three control-plane nodes and two workers. All five run workloads, and each gives an NVMe drive to a Rook-Ceph cluster for block storage. Flux reconciles it from [`kubernetes/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes).
- **The NAS**: a TrueNAS SCALE host with ZFS for bulk storage, shared with the cluster over NFS and SMB, and the destination of its backups. It also runs a few Docker Compose stacks from [`docker/nas/`](https://github.com/qnimbus/home-lab/tree/main/docker/nas), deployed by doco-cd: services that sit next to the storage, or that must keep working when the cluster is down (BGP, Traefik, DNS records, the LLM servers on its GPU).

What the cluster uses on the NAS:

```mermaid
graph TD
    subgraph cluster["Talos cluster"]
        apps["Apps"] --> ceph[("Rook-Ceph: block volumes")]
    end
    subgraph nas["NAS"]
        zfs[("ZFS: NFS and SMB shares")]
        stacks["Compose stacks: Garage, llama.cpp, ..."]
    end
    apps -- "bulk volumes, PVC backups" --> zfs
    apps -- "database backups (S3), model calls" --> stacks
```

How traffic reaches the apps:

```mermaid
graph TD
    internet(["Internet"]) --> tunnel["Cloudflare Tunnel"] --> ext["envoy-external"]
    lan(["LAN"]) --> udm["UDM"] --> int["envoy-internal"]
    ext --> apps["Apps in the cluster"]
    int --> apps
    lan --> traefik["Traefik"] --> stacks["Compose stacks on the NAS"]
```

Nobody runs `kubectl apply` or `docker compose up` to deploy: merging to `main` is the deploy. [GitOps](gitops.md) has how a commit gets there.

> **If infrastructure or configuration matters, it belongs in Git.**

Manual changes happen, but they are the exception, and the resulting state goes back into the repository.

## Core components

| Component | Role |
| --- | --- |
| [Talos Linux](https://www.talos.dev) | Immutable, API-driven OS for the nodes ([Talos](../../platforms/kubernetes/talos.md)) |
| [Cilium](https://cilium.io) | eBPF CNI, kube-proxy replacement, BGP-announced LoadBalancer IPs, [network policies](../networking/network-policies.md) |
| [Flux](https://fluxcd.io) | Reconciles `kubernetes/` into the cluster ([GitOps](gitops.md)) |
| [Envoy Gateway](https://gateway.envoyproxy.io) | Gateway API implementation (`envoy-internal`, `envoy-external`) |
| [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/) | Carries internet traffic to `envoy-external` over an outbound connection from the cluster |
| [Tailscale](https://tailscale.com) | Remote access: the operator's subnet router and exit node |
| [cert-manager](https://cert-manager.io) | TLS certificates for the gateways |
| [external-dns](https://github.com/kubernetes-sigs/external-dns) | Split-horizon DNS: UniFi for private records, Cloudflare for public ones |
| [External Secrets](https://external-secrets.io) | Kubernetes Secrets from 1Password, through 1Password Connect ([Secrets](secrets.md)) |
| [Pocket ID](https://pocket-id.org) | The identity provider: passkey logins, which apps use over OIDC, natively or through the `gateway-oidc` component ([App Notes](../../platforms/kubernetes/app-notes.md#security)) |
| [Rook](https://rook.io) / [Ceph](https://ceph.io) | Replicated block storage on the nodes' NVMe drives ([Rook-Ceph](../storage/ceph.md)) |
| [OpenEBS](https://openebs.io) | Node-local volumes, for the PostgreSQL instances and kopiur's caches ([Storage](../storage/index.md#openebs)) |
| [csi-driver-nfs](https://github.com/kubernetes-csi/csi-driver-nfs), [csi-driver-smb](https://github.com/kubernetes-csi/csi-driver-smb) | Volumes on the NAS ([Storage](../storage/index.md)) |
| [Kopiur](https://github.com/home-operations/kopiur) | PVC backups to the NAS, and restores when a PVC is created ([Backups](../storage/backups.md)) |
| [CloudNative-PG](https://cloudnative-pg.io) | A PostgreSQL cluster per app ([PostgreSQL](../storage/postgres.md)) |
| [KEDA](https://keda.sh) | Scales an app to zero while nobody uses it, or while the NAS is unreachable ([Components](../../platforms/kubernetes/components.md)) |
| [Spegel](https://spegel.dev) | Peer-to-peer image mirror: a node pulls an image from another node that has it |
| [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts) | Metrics and alerting ([Alerting](../../operations/alerting/index.md)) |
| [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/), [fluent-bit](https://fluentbit.io) | Logs of every container and the NAS's syslog, with alert rules on them through vmalert |

On the NAS:

| Component | Role |
| --- | --- |
| [TrueNAS SCALE](https://www.truenas.com) | ZFS storage, NFS and SMB shares, the Docker host |
| [doco-cd](https://github.com/kimdre/doco-cd) | Deploys `docker/nas/` from `main`, its own stack included |

Every app in the cluster is listed on [Applications](../../platforms/kubernetes/applications.md), every Compose stack on [Docker](../../platforms/docker/index.md).

## Repository layout

```text
📁 /
├── 📁 .agents/            # Agent skills (add-app, tidy-folder, ...); .claude/skills links here
├── 📁 .github/            # Workflows, reusable actions and their scripts
├── 📁 .mise/              # Pinned toolchain and its lockfiles
├── 📁 ansible/            # NAS inventory and roles
├── 📁 bootstrap/          # Cluster and NAS bring-up (helmfile, kustomize, mod.just)
├── 📁 docker/
│   ├── 📁 nas/            # Compose stacks deployed by doco-cd
│   └── 📁 tools/          # Tools run by hand on the NAS (llama-bench)
├── 📁 docs/               # This site (Zensical project, mod.just)
├── 📁 kubernetes/
│   ├── 📁 apps/           # Applications, one folder per namespace
│   ├── 📁 clusters/       # Flux entry point (the cluster-apps Kustomization)
│   ├── 📁 components/     # Reusable kustomize components
│   └── 📁 talos/          # Talos machine-config templates and version pins
├── 📄 .justfile           # The command runner's entry point (Just recipes)
├── 📄 AGENTS.md           # Repository rules for agents; imports the conventions
└── 📄 CLAUDE.md           # Claude Code's guide to the repository
```

[Kubernetes](../../platforms/kubernetes/index.md) has the layout of an app folder, [Just recipes](../../reference/just-recipes.md) the commands, and [Tooling & validation](../../reference/tooling.md) the tools mise pins and the checks a change goes through.

## Further reading

- [GitOps](gitops.md): how a commit becomes cluster or NAS state
- [Secrets](secrets.md): how 1Password feeds the cluster, the NAS, the workstation and GitHub Actions
