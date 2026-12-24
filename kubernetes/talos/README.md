# Talos

Declarative [Talos Linux](https://www.talos.dev) machine configuration for the cluster, built from
composable multi-document Jinja2 templates (requires **Talos >= 1.15**) and resolved live against
1Password. Nothing here is applied automatically — configs are rendered on demand and pushed to
nodes with `talosctl`.

## Layout

| Path                                    | Purpose                                                     |
| --------------------------------------- | ----------------------------------------------------------- |
| `cluster.yaml.j2`                       | Documents applied to every node                             |
| `controlplane.yaml.j2`                  | Control-plane-only documents, including `machine.type`      |
| `workers.yaml.j2`                       | Worker-only documents                                       |
| `nodes/<role>/<node>.yaml.j2`           | Per-node documents (hostname, addresses, disks, zone)       |
| `nodes/<role>/<node>.schematic.yaml.j2` | Optional per-node schematic override                        |
| `schematic.yaml.j2`                     | Shared [Image Factory](https://factory.talos.dev) schematic |
| `version.yaml`                          | Talos and Kubernetes version pins                           |
| `mod.just`                              | Recipes (`just talos ...`)                                  |

Per-node files are named by **IP address**, not hostname — `talosconfig` and `mod.just` both
address nodes by IP.

## Secrets (1Password)

All sensitive values are `op://homelab-restricted/talos/...` references resolved at render time — nothing
sensitive is ever checked into this repo. Item `talos` (Secure Note) in the `homelab-restricted` vault, next to `cluster` (see `docs/content/infrastructure/architecture/secrets.md` for why that vault is kept apart):

| Field                               | Meaning                                                 |
| ----------------------------------- | ------------------------------------------------------- |
| `MACHINE_CA_CRT` / `_KEY`           | Machine (OS) CA — signs node/admin certs                |
| `MACHINE_TOKEN`                     | trustd/PKI join token (`trustdinfo.token`)              |
| `CLUSTER_CA_CRT` / `_KEY`           | Kubernetes CA                                           |
| `CLUSTER_TOKEN`                     | etcd/cluster bootstrap token (`secrets.bootstraptoken`) |
| `CLUSTER_AGGREGATORCA_CRT` / `_KEY` | API aggregation layer CA                                |
| `CLUSTER_ETCD_CA_CRT` / `_KEY`      | etcd CA                                                 |
| `CLUSTER_SERVICEACCOUNT_KEY`        | Kubernetes ServiceAccount signing key                   |
| `CLUSTER_SECRETBOXENCRYPTIONSECRET` | etcd encryption-at-rest secret                          |
| `CLUSTER_ID` / `CLUSTER_SECRET`     | Talos cluster discovery identity                        |

`MACHINE_TOKEN` and `CLUSTER_TOKEN` look interchangeable but aren't — Talos derives them from two
different source fields (`trustdinfo.token` vs. `secrets.bootstraptoken`) for two different
purposes (trustd join vs. etcd bootstrap). Mixing them up is a real, easy-to-make mistake.

When verifying secrets (e.g. after editing the 1Password item), compare by **SHA-256 hash**, never
by printing raw values — `op read op://homelab-restricted/talos/FIELD | sha256sum`.

These secrets are re-expressions of the cluster's existing CA/tokens, not new material — never
regenerate them (`talosctl gen secrets`) against a live cluster; that re-bootstraps it.

## `talosconfig` (the admin credential)

**Lives at the repo root** (`mise` sets `TALOSCONFIG` there — see `.mise/config.toml`), not in
this directory. It's `talosctl`'s equivalent of a kubeconfig: a client certificate signed by the
machine CA, plus the endpoint/node list, letting `talosctl` authenticate to every node's `apid`.
Every bare `talosctl` call in `mod.just` relies on that env var. It is **never** touched by the
render/apply workflow below.

**Its client certificate expires**, a year after it was minted; so does the one in the
`kubeconfig`. Both files, with their expiry dates, are kept in the 1Password item
`homelab-restricted/cluster`, whose `next expiry` date carries an expiry alert set in the
1Password app: `just bootstrap store-configs` writes them, `just bootstrap restore-configs` fetches
them onto a new machine. Changing the item removes the alert, so set it again after every
change (see `bootstrap/README.md`).

To renew both before they expire, or to replace a talosconfig lost everywhere:

```sh
just talos gen-talosconfig
just talos gen-kubeconfig
```

`gen-talosconfig` needs no working credential: it rebuilds a Talos-native `secrets.yaml` from the
fields above and runs `talosctl gen config --with-secrets` to mint a new client certificate signed
by the same CA, with the control-plane nodes as endpoints and every node under `nodes/` as nodes.
`gen-kubeconfig` needs that talosconfig: it fetches a kubeconfig with a new certificate from a
control-plane node. Each checks the new file against the cluster (and asks before keeping one the
cluster rejects), replaces the file at the repo root and runs `store-configs` for it. Neither
certificate can be revoked, so the old ones keep working until they expire. The steps, with the
expiry alert, are in the Bootstrap runbook on the docs site.

## Rendering & applying

`just talos render-config <node>` builds the final machine config in three layers:

```sh
talosctl machineconfig patch <(cluster.yaml.j2) \
    -p @<(controlplane.yaml.j2 | workers.yaml.j2) \
    -p @<(nodes/<role>/<node>.yaml.j2)
```

Each layer passes through `minijinja-cli` (strict Jinja templating) and `op inject` (1Password
resolution) before `talosctl` merges them. The role layer then has the etcd CA decoded from base64,
because `EtcdCAConfig` takes PEM while 1Password holds base64. Later patches strategically merge into earlier ones:
documents with the same kind/name are deep-merged, new documents are appended.

- **Directory placement is the single source of truth for a node's role.** The role patch is
  chosen by which `nodes/<role>/` directory contains the node file, and `machine.type` is set by
  the role patch, not the node file.

Common tasks:

```sh
just talos render-config <node>        # render a node's full machine config to stdout
just talos apply-node <node>           # render and apply (talosctl apply-config)
just talos upgrade-node <node>         # upgrade Talos using the node's schematic image
just talos upgrade-k8s <version>       # upgrade Kubernetes across the cluster
just talos download-image <version>    # fetch a metal ISO from the Image Factory
just talos gen-talosconfig             # mint a new talosctl admin credential and store it
just talos gen-kubeconfig              # fetch a new kubeconfig and store it
just talos health / nodes / disks      # cluster status
```

Verify a template refactor by diffing rendered output before/after, then confirming
`render-config <node> | talosctl -n <node> apply-config -f /dev/stdin --dry-run` reports
"No changes." on every node — see Gotchas below for why a clean dry-run still isn't a full
guarantee.

## Registry mirrors

The `RegistryMirrorConfig` documents in `cluster.yaml.j2` send pulls from `docker.io`, `ghcr.io`,
`quay.io` and `registry.k8s.io` through [zot](../../docs/content/platforms/docker/index.md), the
image cache on the NAS. containerd tries Spegel first, then zot, then the registry itself.

Talos and Spegel both write to `/etc/cri/conf.d/hosts`. Spegel's init container merges the two when
its pod starts, so **after applying a change to the mirrors, restart Spegel's pod on that node**:
Talos deletes the files Spegel wrote. Until the restart, the node pulls through zot but not from
the other nodes.

```sh
just talos apply-node <node>
kubectl -n kube-system delete pod -l app.kubernetes.io/name=spegel \
    --field-selector spec.nodeName=<node name>
talosctl -n <node> read /etc/cri/conf.d/hosts/ghcr.io/hosts.toml   # Spegel (:30020), then zot (:5000)
```

A registry added here also goes in `mirroredRegistries` in
[Spegel's values](../apps/kube-system/spegel/app/helm/values.yaml), or Spegel drops its mirror, and
in zot's `config.json`.

## Schematics

The schematic defines the Image Factory build (system extensions, kernel args). `just talos
schematic-id` POSTs it to the factory and returns a content-addressed ID, templated into the
`UnattendedInstallConfig` installer image and used by `download-image`/`upgrade-node`.

Resolution is per node: `nodes/<role>/<node>.schematic.yaml.j2` wins when present, otherwise the
shared `schematic.yaml.j2` applies. Overrides are complete files, not deltas, for nodes whose
hardware diverges from the fleet. None exist today.

## Defragmenting etcd

etcd's database file never shrinks: compaction frees space inside it for reuse, but the file keeps
its size. Talos doesn't defragment on its own, and a reboot or upgrade doesn't either. This is
harmless until the file nears etcd's 2 GiB quota; in practice the trigger is
`etcdDatabaseHighFragmentationRatio`, which fires when less than half the file is in use and more
than 100 MiB is live data.

The file grows mostly during a wave of Helm upgrades: each writes a new release Secret and
re-applies the chart's CRDs, and the old copies count as live until the next compaction. Helm
release history is the largest share of live data, which is why every HelmRelease keeps only 3
revisions (`maxHistory` in
[`cluster-apps`](../clusters/README.md#defaults-patched-onto-every-app)). If live data creeps back
above 100 MiB, the alert fires after every such wave; check the biggest Secrets and CRDs first
rather than raising the alert's floor.

**The `kube-system/etcd-defrag` CronJob defragments every day at 03:00 UTC**
([ahrtr/etcd-defrag](https://github.com/ahrtr/etcd-defrag), see
[kube-system](../apps/kube-system/README.md)). It checks each member against
`dbQuotaUsage > 0.5 || dbSizeFree > 100*1024*1024` and skips one with less than 100 MiB free
and under half of the 2 GiB quota, so most nights it does nothing. When it does defragment, it takes the followers first, hands
leadership to another member before the leader, and waits 30 s between members. Each defrag
blocks its member for a second or so. The alert can still fire after a wave of upgrades: the job
clears it by the next morning.

To run it now, after a wave of upgrades or when the alert fires:

```sh
kubectl -n kube-system create job etcd-defrag-manual-$(date +%s) --from=cronjob/etcd-defrag
kubectl -n kube-system logs -f job/<that job>   # "[Before defragmentation]" lines per member
```

By hand, when the job can't run, one node at a time, the leader last:

```sh
talosctl -n 10.60.0.201,10.60.0.202,10.60.0.203 etcd status   # DB SIZE vs IN USE; note the LEADER
talosctl -n <follower> etcd defrag
talosctl -n <other follower> etcd defrag
talosctl -n <leader> etcd defrag
talosctl -n 10.60.0.201,10.60.0.202,10.60.0.203 etcd status   # IN USE ~100%, same RAFT TERM
```

An unchanged `RAFT TERM` means no leader election happened. The job's `--move-leader` does
change the leader, and so the term; that is a planned handover, not an election after a failure.

## Gotchas

- **`machine.ca`/`cluster.ca` merge as a cert+key unit** — a patch supplying only `key` blanks
  `crt`. `controlplane.yaml.j2` repeats `crt` alongside `key` for this reason. Workers never touch
  `ca` at all, relying on `cluster.yaml.j2`'s fleet-wide `crt`.
- **Several legacy (deprecated) fields are kept on purpose** — their new-style replacement document
  conflicts wholesale once used at all, not just on the overlapping field:
  - `machine.kubelet.*` — `nodeIP` has no home outside it; using `KubeletConfig` at all conflicts.
  - `cluster.network.*` — needed for `cni.name: none` (stops Talos installing Flannel over
    Cilium); `KubeNetworkConfig` has no CNI field.
  - `cluster.allowSchedulingOnControlPlanes` (+ `machine.nodeLabels`/`nodeAnnotations`) — any
    `KubeNodeConfig` document, even an empty one, unconditionally conflicts with this field, with
    no new-style replacement. Non-negotiable for this 5-node cluster (workloads must run on
    control planes).
  - `cluster.secretboxEncryptionSecret` — kept over `KubeEtcdEncryptionConfig` pending independent
    proof of equivalence.
  - `machine.certSANs` — no new-style field exists at all.
- **`KubeTalosAPIAccessConfig` is hard-restricted to control-plane nodes** — Talos rejects it on
  workers outright, so the `home-lab` runner pins its pods to control-plane nodes with a
  `nodeSelector` (see [actions-runner-system](../apps/actions-runner-system/README.md)).
- **`KubeAPIServerConfig` needs two sibling documents to actually start the apiserver**:
  `KubeAuthorizerConfig` (one document per authorizer — `node`/`Node`, `rbac`/`RBAC`) and
  `KubeAuthenticationConfig`. Unlike the deprecated legacy fields they replace, neither has an
  implicit default — omit either and kube-apiserver crash-loops (`authorizers: Required value...`
  or `Object 'Kind' is missing in '{}'`). Found live during rollout: both CP apiservers crashed
  simultaneously for ~9 minutes before the fix (etcd and workloads were unaffected throughout).
  A clean `apply-config --dry-run` doesn't catch this class of bug — it validates schema, not
  whether the resulting process actually starts.
- **`CRICustomizationConfig` doesn't write a discrete file.** It merges into a computed
  `/etc/cri/conf.d/cri.toml` — check that file's header comments (merge sources by hash) or the
  `customizationconfigs.cri.talos.dev` resource to confirm a change applied.
