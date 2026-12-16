---
description: Cluster nodes, the NAS, network gear and power
icon: material/server
---

# Hardware

## Cluster nodes

Five small-form-factor machines run Talos. All five run workloads, the control-plane nodes included, and each gives one NVMe drive to Ceph.

Three of the five exist to manage the cluster. Any resemblance to a real organisation is purely coincidental.

| Node | Role | Machine | CPU | RAM | Address |
| --- | --- | --- | --- | --- | --- |
| `talos-cp-01` | Control plane | Minisforum MS-A2 | AMD Ryzen 9 9955HX (16C/32T) | 96 GB ECC | `10.60.0.201` |
| `talos-cp-02` | Control plane | Lenovo ThinkCentre M90q | Intel Core i5-10500T (6C/12T) | 64 GB | `10.60.0.202` |
| `talos-cp-03` | Control plane | Lenovo ThinkCentre M90q | Intel Core i5-10500T (6C/12T) | 64 GB | `10.60.0.203` |
| `talos-worker-01` | Worker | Lenovo ThinkCentre M920q | Intel Core i5-8500T (6C/6T) | 32 GB | `10.60.0.204` |
| `talos-worker-02` | Worker | Lenovo ThinkCentre M920q | Intel Core i5-8600T (6C/6T) | 64 GB | `10.60.0.205` |

The Kubernetes API is at `10.60.0.2`, a Talos layer-2 VIP on the control-plane nodes, so it stays reachable without Cilium. Cilium also announces it to the gateway over BGP, which spreads routed clients across the nodes.

### Per node

| Part | `talos-cp-01` | The others |
| --- | --- | --- |
| System disk | Kingston NV3 1 TB | 1 TB NVMe (Kingston NV3, GoodRam IRDM Pro Nano or Crucial P310) |
| Ceph OSD | Crucial T500 2 TB | Crucial T500 2 TB (`talos-worker-01`: Crucial P310 2 TB) |
| Management NIC | Onboard 2.5 GbE | Onboard 1 GbE |
| Storage NIC | Onboard Intel X710, 2 × 10 GbE SFP+ | Intel X520-DA2, 2 × 10 GbE SFP+ |

The two storage ports are an LACP bond (`bond-storage`, MTU 9000) on the storage network, `10.200.0.0/24`. Ceph and the NAS mounts use it, and everything else uses the management NIC, which also carries a tagged IoT VLAN. Each node's disks and NICs are pinned in its file under [`kubernetes/talos/nodes/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/talos/nodes), named by its address.

## NAS

A Minisforum N5 Pro running TrueNAS SCALE: the bulk storage for the cluster, the destination of its backups, and the host for the [Docker stacks](../../platforms/docker/index.md).

| Part | |
| --- | --- |
| CPU | AMD Ryzen AI 9 HX PRO 370, with the Radeon GPU the llama.cpp stack uses |
| RAM | 64 GB DDR5 ECC |
| Data pool | 4 × 12 TB WD Red Plus |
| Metadata | Mirrored NVMe special vdev |
| Network | 2 × 10 GbE LACP bond on the storage network (`10.200.0.41`, where the cluster mounts it), plus the LAN and IoT networks |

## Network

A UniFi network:

- **UniFi Dream Machine Pro Max** as gateway and firewall, peering BGP with Cilium and the NAS.
- **UniFi aggregation switch** for the 10 GbE SFP+ links to the nodes and the NAS.
- **2.5 GbE WAN** uplink, with a fallback connection.
- **VLANs** for LAN, guest, IoT, cameras, Kubernetes and storage, so household traffic stays apart from the cluster's.

The rest of the household's interest in VLAN topology begins and ends with "is the Wi-Fi down?".

[Networking](../networking/index.md) has the addressing and how traffic reaches the apps.

## Power

Two UniFi UPSes, `ups-2u` and `ups-tower`. `nut-exporter` reads them over NUT, with battery alerts and a Grafana dashboard.
