---
description: Cilium's service topology turned on, so Spegel's NodePort serves image pulls from the node's own Spegel pod
---

# Cilium service topology for Spegel

On 2026-12-09 Cilium's `loadBalancer.serviceTopology` was turned on. Since
Spegel 0.8, image pulls were meant to stay on the node that makes them, but
Cilium spread them over every node's Spegel pod. Nothing was broken: pulls
worked, with an extra hop to another node. This page has what changed, how it
was found and how to check it. The change is
[#580](https://github.com/qnimbus/home-lab/pull/580).

## What moved

Spegel 0.8 dropped the `hostPort` its chart used to give the registry. The
mirror config it writes for containerd now points at the Service's NodePort,
`http://$(NODE_IP):30020`, and the `spegel-registry` Service asks for
`trafficDistribution: PreferSameNode`, so that each node reaches its own
Spegel pod. Kubernetes puts the matching `hints.forNodes` on the
EndpointSlices.

Cilium's kube-proxy replacement honours `trafficDistribution` only when
`enable-service-topology` is on (Helm `loadBalancer.serviceTopology`, default
`false`): `DefaultSelectBackends` in Cilium's
[`pkg/loadbalancer/writer/writer.go`](https://github.com/cilium/cilium/blob/main/pkg/loadbalancer/writer/writer.go)
checks that flag before it prefers same-node backends. The cluster ran
Cilium 1.20.5 and Spegel 0.8.3 with the flag off.

The gap came to light through bykaj's write-up of the same migration,
[Cilium 1.20](https://docs.bykaj.com/operations/history/2026-10-cilium-1-20/),
which upgraded Cilium to 1.20 for this reason and turned the flag on with it.
That page also names a trap this cluster doesn't have: a
`service.kubernetes.io/topology-mode: auto` annotation left on the Spegel
Service by its bootstrap install, which takes precedence over
`trafficDistribution`. No Service here carries a topology annotation.

## The steps

1. Confirmed the gap on the live cluster, on `talos-cp-03`:
   `cilium-config` had `enable-service-topology=false`, the `spegel-registry`
   EndpointSlices carried `hints.forNodes` for every node, and
   `cilium-dbg service list` showed `0.0.0.0:30020` with all five Spegel pods
   as backends.
2. Set `loadBalancer.serviceTopology: true` in
   [cilium's values](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/cilium/app/helm/values.yaml).
   Rendered against chart 1.20.5, the only change is
   `enable-service-topology: "true"` in `cilium-config`; the agents restart
   to pick it up. `spegel-registry` is the only Service with
   `trafficDistribution`, so no other Service changes behaviour.
3. Removed `service.registry.hostPort: 29999` from
   [spegel's values](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/spegel/app/helm/values.yaml).
   Chart 0.8.3 no longer reads it: the render is the same without it.

## Checking it

In each Cilium agent, the NodePort should list one backend, the Spegel pod on
that node:

```bash
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg service list | grep -A5 '0.0.0.0:30020'
```

`kubectl exec ds/cilium` picks one agent; repeat with
`kubectl -n kube-system exec <cilium-pod> ...` for the others. If a node's
Spegel pod is not ready, Cilium falls back to all backends, so pulls keep
working while it restarts.

## Left over

Nothing. The [kube-system README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)
has the dependency between the two settings under Gotchas.
