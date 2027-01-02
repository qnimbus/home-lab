---
description: How runtime secrets reach the cluster, the NAS, the workstation's bootstrap tooling and GitHub Actions
---

# Secrets

No secret is in Git. Every one lives in 1Password and is read from there by whatever needs it, along four paths:

| Who reads           | How                                                     | Vault     | Credential it reads with                                    |
| ------------------- | ------------------------------------------------------- | --------- | ----------------------------------------------------------- |
| The cluster         | External Secrets, through 1Password Connect             | `homelab` | Connect's credentials file and access token, from bootstrap |
| The NAS             | doco-cd, at deploy time                                 | `homelab` | A service account token, from `just bootstrap nas`          |
| The workstation     | `op inject`, for bootstrap and Talos configs; the admin credentials | `homelab`, `homelab-restricted` | The signed-in `op` session                                  |
| GitHub Actions      | `1password/load-secrets-action`                         | `GitHub`  | A service account token, the repository secret `OP_SERVICE_ACCOUNT_TOKEN` |

An item is found by its title on every path. Titles have to differ in more than case: see [ExternalSecret conventions](../../reference/conventions/external-secrets.md#1password-item-titles-must-differ-in-more-than-case).

## Kubernetes: External Secrets

The [External Secrets Operator](https://external-secrets.io) turns an `ExternalSecret` into a Kubernetes Secret. It reads the `homelab` vault through [1Password Connect](https://developer.1password.com/docs/connect/), which runs in the cluster, by way of one `ClusterSecretStore`, `onepassword`. The operator, Connect and the store are the [`external-secrets` namespace](#the-external-secrets-namespace).

```text
ExternalSecret ─▶ operator ─▶ ClusterSecretStore onepassword ─▶ onepassword-connect ─▶ 1Password
PushSecret     ─▶ operator ─▶                  (same path, writing)
```

- **How to write one** is in [ExternalSecret conventions](../../reference/conventions/external-secrets.md): every field of an item, prefixed with the app's name.
- **A value for `${VAR}` substitution** that mustn't go into the plaintext `cluster-settings` ConfigMap comes from an ExternalSecret too, read through the app's own `postBuild.substituteFrom` (as `network/cloudflare-tunnel` does).
- **Writing back:** seven `PushSecret`s copy the gateways' TLS certificates into 1Password (`network/certificates`), so a rebuilt cluster restores them instead of asking Let's Encrypt again. An eighth copies the `claude-code` LiteLLM key, for [Claude Code on a workstation](../../platforms/kubernetes/ai.md#workstation-setup). They use `deletionPolicy: None`: deleting one leaves the item. Every item they write carries the 1Password tag `pushsecret`, which tells it apart from the ones kept by hand: see [the convention](../../reference/conventions/external-secrets.md#tag-every-item-a-pushsecret-writes).
- **The chicken and egg:** Connect needs its own credentials before any `ExternalSecret` can work, and Flux needs its GitHub App key before it can start. Bootstrap renders both Secrets from 1Password with `op inject` and applies them first ([`bootstrap/kubernetes/kustomize/manifests`](https://github.com/qnimbus/home-lab/tree/main/bootstrap/kubernetes/kustomize/manifests)). Nothing in Git recreates or rotates them afterwards.
- **A failed lookup keeps the old value.** The `ExternalSecret` turns not Ready and the Secret stays as it was, so the app keeps running on the last value it got.

### The `external-secrets` namespace

[`kubernetes/apps/external-secrets`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/external-secrets) holds the operator, Connect and the store. Other apps don't `dependsOn` anything here: see [Flux Kustomization conventions](../../reference/conventions/flux-kustomization.md).

| Kustomization         | What it does                                                   | Notes                                                                    |
| --------------------- | -------------------------------------------------------------- | ------------------------------------------------------------------------ |
| `external-secrets`    | The operator, its admission webhook and its cert-controller    | Installs the `external-secrets.io` CRDs. Two replicas of each component. |
| `onepassword-connect` | 1Password Connect: the `api` and `sync` containers in one pod  | In-cluster only, no route. Reads `onepassword-connect-secrets`.          |
| `onepassword-store`   | The [`onepassword` ClusterSecretStore](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/external-secrets/external-secrets/stores/onepassword/clustersecretstore.yaml) | Lives in `external-secrets/ks.yaml`, after the operator. |

- **Bootstrap installs this namespace before Flux exists**, from the same files Flux reconciles later: both releases from their `app/` folders, then the ClusterSecretStore with a plain `kubectl apply` ([`apps.yaml`](https://github.com/qnimbus/home-lab/blob/main/bootstrap/kubernetes/helmfile/apps.yaml)). Flux itself needs a secret from 1Password to start.
- **`onepassword-store` is a Kustomization of its own** so that its `wait: true` reports the store's health on its own (see below). It has no `dependsOn` on `external-secrets`: bootstrap installs the operator, CRDs included, and applies the store before Flux starts.

#### Operating

```bash
kubectl get clustersecretstore onepassword             # Ready = Connect reachable and the token valid
kubectl get externalsecret -A | grep -v SecretSynced   # everything that isn't synced
just k8s sync-es <ns> <name>                           # force one to sync now
just k8s sync es                                       # force them all
grep -rn -A5 "key: <item>" kubernetes                  # what reads an item
kubectl -n external-secrets logs deploy/onepassword-connect -c connect-api
```

The recipes are on [Just recipes](../../reference/just-recipes.md#just-k8s).

#### Gotchas

- **Keep `leaderElect: true` while the operator has two replicas.** Without it both replicas reconcile. A `PushSecret` to 1Password is "find the item by title, else create it", which isn't atomic, so two replicas pushing an item that doesn't exist yet each create one and leave duplicates in the vault. With it only the leader reconciles, which also halves the calls to Connect. When the leader pod goes away, new syncs and pushes wait for the lease to move (about 15s); Secrets that are already synced are unaffected.
- **The second replica is there for node failures.** Each component's two pods are forced onto different nodes (`topologySpreadConstraints` with `DoNotSchedule`), so losing a node leaves a webhook serving admission and a standby operator ready. The spread is per component, not across the three: `matchLabelKeys: pod-template-hash` narrows the shared `app.kubernetes.io/instance` selector to one ReplicaSet, so one node can hold a pod of each.
- **Connect is a single replica**, and every sync goes through it. While it is down, existing Secrets stay as they are; new and changed `ExternalSecret`s wait and retry.
- **Connect logs at `warn`.** At the chart's `info` it logs every request, the kubelet's probes included, which dominates this namespace's log volume. `warn` still shows authentication and upstream errors. Set it back to `info` in [`values.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/external-secrets/onepassword-connect/app/helm/values.yaml) when debugging a lookup.
- **`onepassword-store` keeps `wait: true` although nothing depends on it.** It makes the Kustomization not Ready while the store is, so a broken store (Connect unreachable, token rejected) reaches Alertmanager through the namespace's Flux Alert. Nothing else alerts on the store. Flux only looks when it reconciles, so this can lag by up to its interval.
- **The `onepassword-connect` release is labelled `crds.flux.home.arpa/disabled`.** The chart ships the 1Password operator's `OnePasswordItem` CRD in `crds/`, and that operator isn't installed. Bootstrap's helmfile doesn't read the label and installs the CRD on a fresh cluster; it is unused there too.
- **All three Kustomizations carry `substitution.flux.home.arpa/disabled`.** Bootstrap reads these files verbatim, so a `${VAR}` here would work under Flux and break the next bootstrap. Don't add one; see [`kubernetes/clusters/README.md`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/clusters/README.md).
- **The operator's CRDs are templated without `helm.sh/resource-policy: keep`**, so uninstalling, renaming or moving the `external-secrets` release deletes every `ExternalSecret` and `PushSecret` in the cluster. That is an accepted exception ([Helm CRDs conventions](../../reference/conventions/helm-crds.md)): Flux re-applies them and the operator refills the Secrets. Use the `helm-crds` skill before touching the release.
- **A wrong key in a `target.template` renders an empty value, with no error.** The `ExternalSecret` still reports `SecretSynced`. Check the Secret's content, not its status.

## NAS: doco-cd

A Compose stack's secrets are `op://homelab/<item>/<field>` references under `external_secrets` in [`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml). doco-cd resolves them at every deploy with its own service account and hands them to the stacks as variables, which a compose file uses as `${VAR}`:

```yaml
external_secrets:
  UNIFI_API_KEY: op://homelab/unifi/API_KEY
```

The map is shared by every stack, so the variable name carries the app's prefix and the 1Password field doesn't. The service account token (`homelab/doco-cd/OP_SERVICE_ACCOUNT_TOKEN`) is written to the NAS by `just bootstrap nas`. A new `op://` reference needs nothing on the NAS; a doco-cd change that needs a new secret file there does, and `just bootstrap nas` has to run before it merges.

## Workstation: `op inject`

The Talos machine configs (`kubernetes/talos/*.j2`) and the bootstrap Secrets contain `op://` references that `op` resolves locally. The root `.justfile`'s `template` recipe renders a template and pipes it through `op inject`; `just talos` and `just bootstrap` use it, and both need a signed-in `op`.

The root of trust of the cluster and the NAS is kept in a vault of its own, `homelab-restricted`, in three items:

- **`talos`**: the cluster's certificate authorities, tokens and keys, which the Talos templates read. Anyone holding the machine CA key can mint admin credentials at will.
- **`cluster`**: the admin credentials themselves, `kubeconfig` and `talosconfig`. `just bootstrap store-configs` writes them, with their certificates' expiry dates, and `just bootstrap restore-configs` fetches them onto a new machine.
- **`truenas-config`**: the [TrueNAS configuration](../storage/nas.md#the-truenas-configuration) with its secret seed, which unlocks every password and key saved in TrueNAS.

Whoever holds one of the first two controls every node and every workload, and the third opens the NAS, so the vault is not shared with Connect, doco-cd or any service account: a compromised pod or NAS container that can read `homelab` must not be able to read these. Don't grant one access to it, and don't move any of them into `homelab`.

## GitHub Actions

Workflows load their credentials with `1password/load-secrets-action` and a service account whose token is the repository secret `OP_SERVICE_ACCOUNT_TOKEN`. Every reference is to the `GitHub` vault:

| Item           | Read by                                    | For                                             |
| -------------- | ------------------------------------------ | ----------------------------------------------- |
| `github-bot`   | `renovate.yaml`, `labeler.yaml`, `claude-review.yaml` | The GitHub App the workflows act as      |
| `claude-review` | `claude-review.yaml`                      | Claude Code's OAuth token                       |

Keep CI credentials in `GitHub` and everything else in `homelab`, so the token GitHub holds needs no access to `homelab`.
