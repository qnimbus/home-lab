---
description: Check the cluster after a change or when something seems wrong, without changing anything
---

# Health check

A read-only sweep of Flux, workloads, nodes and Ceph. Run it after a merge has
been applied, or when something seems wrong. The full version, with the
filters for routine noise, is the
[`check-cluster-health`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/check-cluster-health/SKILL.md)
skill: ask Claude Code "is the cluster healthy?" to run it.

Fixes go through Git. Nothing here changes the cluster.

## Steps

1. **Nodes and Flux:**

    ```bash
    kubectl get nodes -o wide
    kubectl get kustomizations,helmreleases -A
    flux get sources all -A
    ```

    A `False`, or an `Unknown` that lasts longer than a couple of intervals,
    is a finding, unless the object is suspended.

2. **Workloads:**

    ```bash
    kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
    kubectl get pvc -A | grep -v Bound
    kubectl get certificates,externalsecrets -A
    ```

    Also look for crash-looping containers: a `Running` pod with recent
    restarts. A high restart count whose last restart was days ago isn't one.

3. **Warning events,** without the ones that fire on every backup run:

    ```bash
    bash .agents/skills/check-cluster-health/scripts/warning-events.sh
    ```

4. **Ceph:**

    ```bash
    kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
    ```

    `HEALTH_WARN` during a Rook upgrade, and `(muted: ...)` checks, are
    expected.

5. **Alerts** that are firing and not silenced:

    ```bash
    kubectl get --raw '/api/v1/namespaces/observability/services/kube-prometheus-stack-alertmanager:9093/proxy/api/v2/alerts?active=true&silenced=false&inhibited=false' |
      jq -r '.[] | "\(.labels.alertname) [\(.labels.severity // "-")] \(.labels.namespace // "-")"'
    ```

6. **Rule out known noise** before chasing a finding: see
   [Known noise](../troubleshooting/known-noise.md).
