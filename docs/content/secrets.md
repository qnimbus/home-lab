---
description: How runtime secrets reach the cluster, the NAS, the workstation's bootstrap tooling and GitHub Actions
hide:
  - navigation
  - toc
  - footer
  - feedback
---

# Secrets

No secret is in Git. Every one lives in 1Password and is read from there by whatever needs it, along four paths:

| Who reads           | How                                                     | Vault     | Credential it reads with                                    |
| ------------------- | ------------------------------------------------------- | --------- | ----------------------------------------------------------- |
| The cluster         | External Secrets, through 1Password Connect             | `homelab` | Connect's credentials file and access token, from bootstrap |
| The NAS             | doco-cd, at deploy time                                 | `homelab` | A service account token, from `just bootstrap nas`          |
| The workstation     | `op inject`, for bootstrap and Talos configs; the admin credentials | `homelab`, `homelab-restricted` | The signed-in `op` session                                  |
| GitHub Actions      | `1password/load-secrets-action`                         | `GitHub`  | A service account token, the repository secret `OP_SERVICE_ACCOUNT_TOKEN` |

An item is found by its title on every path. Titles have to differ in more than case: see [ExternalSecret conventions](reference/conventions/external-secrets.md#item-titles-differ-in-more-than-case).

## The cluster: External Secrets

The [External Secrets Operator](https://external-secrets.io) turns an `ExternalSecret` into a Kubernetes Secret. It reads the `homelab` vault through [1Password Connect](https://developer.1password.com/docs/connect/), which runs in the cluster, by way of one `ClusterSecretStore`, `onepassword`. The operator, Connect and the store are in [`kubernetes/apps/external-secrets`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/external-secrets), whose README has how they fit together and their gotchas.

```text
ExternalSecret ─▶ operator ─▶ ClusterSecretStore onepassword ─▶ onepassword-connect ─▶ 1Password
PushSecret     ─▶ operator ─▶                  (same path, writing)
```

- **How to write one** is in [ExternalSecret conventions](reference/conventions/external-secrets.md): every field of an item, prefixed with the app's name.
- **A value for `${VAR}` substitution** that mustn't go into the plaintext `cluster-settings` ConfigMap comes from an ExternalSecret too, read through the app's own `postBuild.substituteFrom` (as `network/cloudflare-tunnel` does).
- **Writing back:** seven `PushSecret`s copy the gateways' TLS certificates into 1Password (`network/certificates`), so a rebuilt cluster restores them instead of asking Let's Encrypt again. They use `deletionPolicy: None`: deleting one leaves the item.
- **The chicken and egg:** Connect needs its own credentials before any `ExternalSecret` can work, and Flux needs its GitHub App key before it can start. Bootstrap renders both Secrets from 1Password with `op inject` and applies them first ([`bootstrap/kubernetes/kustomize/manifests`](https://github.com/qnimbus/home-lab/tree/main/bootstrap/kubernetes/kustomize/manifests)). Nothing in Git recreates or rotates them afterwards.
- **A failed lookup keeps the old value.** The `ExternalSecret` turns not Ready and the Secret stays as it was, so the app keeps running on the last value it got.

```bash
kubectl get externalsecret -A | grep -v SecretSynced   # everything that isn't synced
just k8s sync-es <ns> <name>                           # force one to sync now
just k8s sync es                                       # force them all
grep -rn -A5 "key: <item>" kubernetes                  # what reads an item
```

## The NAS: doco-cd

A Compose stack's secrets are `op://homelab/<item>/<field>` references under `external_secrets` in [`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml). doco-cd resolves them at every deploy with its own service account and hands them to the stacks as variables, which a compose file uses as `${VAR}`:

```yaml
external_secrets:
  UNIFI_API_KEY: op://homelab/unifi/API_KEY
```

The map is shared by every stack, so the variable name carries the app's prefix and the 1Password field doesn't. The service account token (`homelab/doco-cd/OP_SERVICE_ACCOUNT_TOKEN`) is written to the NAS by `just bootstrap nas`. A new `op://` reference needs nothing on the NAS; a doco-cd change that needs a new secret file there does, and `just bootstrap nas` has to run before it merges.

## The workstation: `op inject`

The Talos machine configs (`kubernetes/talos/*.j2`) and the bootstrap Secrets contain `op://` references that `op` resolves locally. The root `.justfile`'s `template` recipe renders a template and pipes it through `op inject`; `just talos` and `just bootstrap` use it, and both need a signed-in `op`.

The cluster's root of trust is kept in a vault of its own, `homelab-restricted`, in two items:

- **`talos`**: the cluster's certificate authorities, tokens and keys, which the Talos templates read. Anyone holding the machine CA key can mint admin credentials at will.
- **`cluster`**: the admin credentials themselves, `kubeconfig` and `talosconfig`. `just bootstrap store-configs` writes them, with their certificates' expiry dates, and `just bootstrap restore-configs` fetches them onto a new machine.

Whoever holds either controls every node and every workload, so the vault is not shared with Connect, doco-cd or any service account: a compromised pod or NAS container that can read `homelab` must not be able to read these. Don't grant one access to it, and don't move either item into `homelab`.

## GitHub Actions

Workflows load their credentials with `1password/load-secrets-action` and a service account whose token is the repository secret `OP_SERVICE_ACCOUNT_TOKEN`. Every reference is to the `GitHub` vault:

| Item           | Read by                                    | For                                             |
| -------------- | ------------------------------------------ | ----------------------------------------------- |
| `github-bot`   | `renovate.yaml`, `labeler.yaml`, `claude-review.yaml` | The GitHub App the workflows act as      |
| `claude-review` | `claude-review.yaml`                      | Claude Code's OAuth token                       |

Keep CI credentials in `GitHub` and everything else in `homelab`, so the token GitHub holds needs no access to `homelab`.
