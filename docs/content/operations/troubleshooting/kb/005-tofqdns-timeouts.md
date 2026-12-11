---
description: 'Requests allowed by a toFQDNs egress rule hang until they time out'
---

# KB-005 :: `toFQDNs` egress rule times out

From [bykaj's KB-006](https://docs.bykaj.com/operations/troubleshooting/kb/006-tofqdns-timeouts/), adapted to this repository. The reason CoreDNS here runs without `autopath`.

## Symptom

After a `CiliumNetworkPolicy` with `toFQDNs: matchName: <host>` is applied,
requests to that host hang until they time out, with no connection reset.
`CiliumEgressPolicyDenied` fires. A lookup of the name from another pod looks
fine.

## Cause

Cilium's DNS proxy learns which addresses belong to `<host>` from the pod's
DNS answers. With CoreDNS `autopath`, the pod's first search-path query
(`<host>.<namespace>.svc.cluster.local`) comes back as a CNAME to the real
host, so Cilium ties the addresses to that name instead of `<host>`, and
`matchName: <host>` never matches. The rule also needs
`rules: dns: [{matchPattern: "*"}]` on the policy's CoreDNS entry, or the
lookups never pass through the proxy at all.

## Fix

Check both in the policy, and that CoreDNS has no `autopath`. On the Cilium
agent of the pod's node:

```sh
kubectl -n kube-system exec <cilium-pod> -c cilium-agent -- cilium-dbg fqdn cache list
kubectl -n kube-system exec <cilium-pod> -c cilium-agent -- hubble observe --verdict DROPPED --last 50
```

The cache must list `<host>` itself.

## Prevention

CoreDNS runs without `autopath` (see the [`kube-system` notes](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)),
and [Network policies](../../../infrastructure/networking/network-policies.md) says how to
write and test a rule. After merging an egress policy, send a real request
through it: a server-side dry run doesn't test this.
