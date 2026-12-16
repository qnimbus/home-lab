---
description: How the cluster, the NAS and the repository fit together
icon: material/sitemap
---

# Architecture

The platform has two halves, both driven from this one Git repository:

- **The cluster**: five bare-metal nodes running [Talos Linux](https://www.talos.dev), three control-plane nodes and two workers. All five run workloads, and each gives an NVMe drive to a Rook-Ceph cluster for block storage. Flux reconciles it from [`kubernetes/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes).
- **The NAS**: a TrueNAS SCALE host with ZFS for bulk storage, shared with the cluster over NFS and SMB, and the destination of its backups. It also runs a few Docker Compose stacks from [`docker/nas/`](https://github.com/qnimbus/home-lab/tree/main/docker/nas), deployed by doco-cd: services that sit next to the storage, or that must keep working when the cluster is down (BGP, Traefik, DNS records, the LLM servers on its GPU).

```mermaid
graph LR
    subgraph git["GitHub: qnimbus/home-lab"]
        k8s["kubernetes/"]
        docker["docker/nas/"]
    end

    subgraph cluster["Kubernetes cluster (Talos)"]
        flux["Flux"]
        apps["Apps"]
        ceph[("Rook-Ceph")]
    end

    subgraph nas["TrueNAS"]
        doco["doco-cd"]
        stacks["Compose stacks<br/>(FRR, Traefik, dexd, llama.cpp)"]
        zfs[("ZFS pool")]
    end

    k8s -- "webhook / 5m sync" --> flux
    docker -- "webhook / hourly poll" --> doco
    flux --> apps
    apps --> ceph
    doco --> stacks
    apps -- "NFS / SMB / Kopiur backups" --> zfs
    renovate["Renovate"] -- "PRs" --> git
```

Nobody runs `kubectl apply` or `docker compose up` to deploy: merging to `main` is the deploy. [GitOps](gitops.md) has how a commit gets there.

> **If infrastructure or configuration matters, it belongs in Git.**

Manual changes happen, but they are the exception, and the resulting state goes back into the repository.

## Core components

| Component | Role |
| --- | --- |
| [Talos Linux](https://www.talos.dev) | Immutable, API-driven OS for the nodes, configured from Jinja templates ([Talos](../../platforms/kubernetes/talos.md)) |
| [Cilium](https://cilium.io) | eBPF CNI, kube-proxy replacement, BGP-announced LoadBalancer IPs, [network policies](../networking/network-policies.md) |
| [Flux](https://fluxcd.io) | Reconciles `kubernetes/` into the cluster, run by the [Flux Operator](https://fluxoperator.dev) |
| [Envoy Gateway](https://gateway.envoyproxy.io) | Gateway API implementation (`envoy-internal`, `envoy-external`), and the OIDC login in front of apps without one |
| [cert-manager](https://cert-manager.io) | TLS certificates for the gateways |
| [external-dns](https://github.com/kubernetes-sigs/external-dns) | Split-horizon DNS: UniFi for private records, Cloudflare for public ones |
| [cloudflared](https://github.com/cloudflare/cloudflared) | Cloudflare Tunnel for the apps on `envoy-external` |
| [Tailscale operator](https://tailscale.com/kb/1236/kubernetes-operator) | Remote access to the home networks through a subnet router |
| [External Secrets](https://external-secrets.io) | Kubernetes Secrets from 1Password, through 1Password Connect ([Secrets](secrets.md)) |
| [Pocket ID](https://pocket-id.org) | OIDC identity provider for the apps and the gateway login |
| [Rook](https://rook.io) / [Ceph](https://ceph.io) | Replicated block storage on the nodes' NVMe drives ([Rook-Ceph](../storage/ceph.md)) |
| [OpenEBS](https://openebs.io) | Node-local volumes for databases and caches ([Storage](../storage/index.md#openebs)) |
| [csi-driver-nfs](https://github.com/kubernetes-csi/csi-driver-nfs), [csi-driver-smb](https://github.com/kubernetes-csi/csi-driver-smb) | Volumes on the NAS |
| [Kopiur](https://github.com/home-operations/kopiur) | PVC backups to the NAS, and restores when a PVC is created ([Backups](../storage/backups.md)) |
| [CloudNative-PG](https://cloudnative-pg.io) | A PostgreSQL cluster per app ([PostgreSQL](../storage/postgres.md)) |
| [Dragonfly](https://www.dragonflydb.io) | A Redis-compatible cache per app |
| [KEDA](https://keda.sh) | Scales apps to zero when the NAS shares they need stop answering |
| [tuppr](https://github.com/home-operations/tuppr) | Talos and Kubernetes upgrades, declared in Git |
| [Spegel](https://spegel.dev) | Peer-to-peer image mirror between the nodes |
| [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts), [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/) | Metrics, logs and alerting ([Alerting](../../operations/alerting/index.md)) |
| [actions-runner-controller](https://github.com/actions/actions-runner-controller) | Self-hosted GitHub Actions runners |
| [konflate](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/konflate) | Renders each pull request and posts the diff of what it would change |

On the NAS:

| Component | Role |
| --- | --- |
| [TrueNAS SCALE](https://www.truenas.com) | ZFS storage, NFS and SMB shares, the Docker host |
| [doco-cd](https://github.com/kimdre/doco-cd) | Deploys `docker/nas/` from `main`, its own stack included |
| [FRR](https://frrouting.org) | BGP peering with the UniFi gateway |
| [Traefik](https://traefik.io) | TLS and routing for the NAS apps on `<app>.vwn.app` |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | Chat and embedding models on the NAS GPU |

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
│   └── 📁 nas/            # Compose stacks deployed by doco-cd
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

## Pages in this section

- [GitOps](gitops.md): how a commit becomes cluster or NAS state
- [Secrets](secrets.md): how 1Password feeds the cluster, the NAS, the workstation and GitHub Actions
