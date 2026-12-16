---
description: How the platform is built, from the GitOps flow to the hardware, network and storage
icon: material/office-building-cog
---

# Infrastructure

How the platform is built: the design, the machines it runs on, and the
network and storage underneath everything.

- [Architecture](architecture/index.md): how the cluster, the NAS and the
  repository fit together, the GitOps flow and secrets.
- [Hardware](hardware/index.md): the cluster nodes, the NAS, the network gear
  and power.
- [Networking](networking/index.md): how traffic reaches the apps, and which
  pods may talk to what.

Storage is still documented in the folder READMEs in the repository
([`rook-ceph`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/rook-ceph/README.md),
[`components/kopiur`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md),
[`components/postgres`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/README.md),
[`components/nfs`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/nfs/README.md))
until it gets its pages here.
