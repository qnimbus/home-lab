---
description: 'A node drops received packets on a NIC, and the drop counter doesn''t say why'
---

# KB-015 :: Packet drops on a node's NIC

From [bykaj's KB-018](https://docs.bykaj.com/operations/troubleshooting/kb/018-nic-rx-ring-overflow/), where the drops were RX ring overflows on X520 ports. Seen here on the onboard `e1000e` management NICs (`eno1`) instead, up to 2,150 drops a second on talos-worker-01, while the X520 storage ports stayed clean. A reboot reset the counters before they were read. Afterwards all of worker-01's drops were kernel discards, none of them ring overflows.

## Symptom

`CephNodeNetworkPacketDrops` fires for a node:

```text
Node <ip>:9100 experiences packet drop > 0.5% or > 10 packets/s on interface <device>.
```

Or `node_network_receive_drop_total` climbs on an interface without the alert
firing. The rule needs both at once, for a minute (`for: 1m`, set in the
`rook-ceph-cluster` release).

## Cause

`node_network_receive_drop_total` adds two kernel counters together, which
have different causes:

- **The NIC's RX ring was full** (`rx_missed_errors`, and `rx_no_buffer_count`
  on `e1000e`/`igc` or `rx_no_dma_resources` on `ixgbe`). Frames arrive faster
  than the driver takes them off the ring. These are real losses, and a larger
  ring is the fix.
- **The kernel discarded the frame** (`rx_dropped`). The host had no use for
  it: a protocol nothing listens for, or IPv6 on an interface where it is
  disabled (`eno1.30`). Harmless, and it follows the traffic on the network,
  not the node.

The VLAN 30 interfaces (`eno1.30`) drop about the same number of frames on
every node and on the NAS, some 160,000 a week. That is the second kind.

## Fix

1. Read the NIC's own counters on the node. Since node-exporter's ethtool
   collector is on, Prometheus has them:

    ```promql
    rate(node_ethtool_received_missed_errors[5m]) > 0
    ```

    Without it, or for a counter the collector doesn't read, start a debug
    pod on the node:

    ```sh
    kubectl debug node/<node> -n default --profile=sysadmin \
      --image=docker.io/nicolaka/netshoot:latest -- sleep 300
    kubectl -n default exec <pod> -- ethtool -S eno1 | grep -E 'missed|no_buffer|no_dma'
    kubectl -n default exec <pod> -- ethtool -g eno1
    kubectl -n default delete pod <pod>
    ```

    Delete the pod by its exact name. Its counters start at the last boot, so
    look before the node reboots.

2. **If the missed counters climb**, raise the RX ring with an `EthernetConfig`
   document in the node's file under
   [`kubernetes/talos/nodes`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/talos/nodes),
   towards the maximum `ethtool -g` reports (4096 on `e1000e`, which defaults
   to 256):

    ```yaml
    apiVersion: v1alpha1
    kind: EthernetConfig
    name: eno1
    rings:
      rx: 1024
    ```

    Resizing the ring resets the NIC, so the node is briefly off the network.
    Apply one node at a time and wait for Ceph to be healthy in between.

3. **If only `rx_dropped` climbs**, nothing on the node is losing traffic. Find
   what sends the frames rather than tuning the node.

## Prevention

None needed for the kernel's discards. For ring overflows, the ethtool
collector (see the [observability README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md))
records the missed counters, so a burst can be told apart after the fact.

