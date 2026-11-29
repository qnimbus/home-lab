---
description: LiteLLM, the gateway that apps use to call language models, and the operator that runs it
---

# ai

[LiteLLM](https://github.com/BerriAI/litellm), an OpenAI-compatible gateway in front of the language models, run by home-operations' [litellm-operator](https://github.com/home-operations/litellm-operator). It currently fronts the llama.cpp servers on the NAS (`docker/nas/10-llama`). Hosted providers come later; [Before the first paid provider](#before-the-first-paid-provider) lists what has to happen first.

Manifests: [`kubernetes/apps/ai`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai).

## Apps

| App                | What it does                                                                                       | Notes                                              |
| ------------------ | -------------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| `litellm-operator` | The operator and its CRDs (`LiteLLMProxy`, `LiteLLMModel`, `LiteLLMVirtualKey`, ...)               | Chart defaults only                                |
| `litellm`          | The `LiteLLMProxy`, its models, its egress policy, its route and its Postgres ([postgres](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/README.md)) | `dependsOn` `litellm-operator` for the CRDs |

- **In the cluster:** `http://litellm.ai.svc.cluster.local:4000/v1`.
- **Admin UI and API:** `https://litellm.${DOMAIN_CLUSTER}`, on `envoy-internal` only.

## How it fits together

- **The operator renders the proxy.** It turns the `LiteLLMProxy` and every `LiteLLMModel` in the namespace into a ConfigMap (`config.yaml`), a Deployment and a Service, all named `litellm`. A config change rolls the pod through a hash annotation. The route is our own `httproute.yaml`, not the CR's `route` field, like every other app.
- **Models are file-backed** (`store_model_in_db: false`): Git is the only source, and a model added in the Admin UI is gone after the next reconcile.
- **Postgres holds keys, users, teams and spend.** The operator reaches the proxy's admin API with the master key (`apiAccess`) to manage `LiteLLMVirtualKey`s. There is no Dragonfly: one replica needs no shared router state, and a response cache for local models isn't worth one.
- **`litellm-secret`** comes from the 1Password item `litellm`: fields `MASTER_KEY` and `SALT_KEY` become `LITELLM_MASTER_KEY` and `LITELLM_SALT_KEY`. The master key must start with `sk-`. **The salt key encrypts the credentials stored in the database: never change it once the database holds data.**
- **The pod gets no service account token** (`automountServiceAccountToken: false`): it never talks to the Kubernetes API, so a compromised image can't either.
- **`LITELLM_OFFLINE_MODE`** makes LiteLLM use its bundled model cost map and skip every fetch of its own (cost map, Admin UI news and release check, HIBP, tokenizers). **`CHECKPOINT_DISABLE`** stops the Prisma CLI's version check and telemetry at startup. With both, the proxy only ever connects to what its config names, which is what the egress policy relies on.
- **`trusted_proxy_ranges`** is the pod network: Envoy appends the client's address to `X-Forwarded-For`, and the Admin UI's login throttle uses it.

## Models

All in [`app/models/nas.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/litellm/app/models/nas.yaml), named `nas/<model>`, through the NAS's Traefik with the `openai/` provider. llama.cpp loads one model at a time (`--models-max 1`), so the first request for a model that isn't loaded waits for it to load.

| Model                           | Server                  | Notes                                     |
| ------------------------------- | ----------------------- | ----------------------------------------- |
| `nas/Qwen3.6-35B-A3B`           | `llama.${DOMAIN_APP}`      | Vision; reasoning off                     |
| `nas/Qwen3.6-35B-A3B-Thinking`  | `llama.${DOMAIN_APP}`      | Same weights, reasoning on                |
| `nas/Qwen3.8-27B`               | `llama.${DOMAIN_APP}`      |                                           |
| `nas/GLM-OCR`                   | `llama.${DOMAIN_APP}`      | OCR; 16K context                          |
| `nas/harrier-oss-v1-0.6b`       | `embeddings.${DOMAIN_APP}` | Embeddings                                |

`maxInputTokens` is each preset's `ctx-size` in `docker/nas/10-llama/config/`. Change both together.

## Network

`litellm-egress` is a deliberate exception to the cluster's no-NetworkPolicies rule (see `CLAUDE.md`). It is egress-only: the gateway, Prometheus and the operator still reach the proxy. The proxy may connect to:

| Destination           | Port     | Why                                              |
| --------------------- | -------- | ------------------------------------------------ |
| CoreDNS (`kube-dns`)  | 53       | Name lookups                                     |
| `litellm-postgres`    | 5432     | Its database                                     |
| `10.10.2.100/32`      | 443      | Traefik on the NAS, in front of llama.cpp        |

Everything else is dropped, silently: a blocked request times out in LiteLLM. Until [Hubble's drop metric](#before-the-first-paid-provider) is on, check with `hubble observe --namespace ai --verdict DROPPED`. A new destination needs a rule here first: a provider host (by FQDN, see below), an MCP server, Traefik moving to another address.

## What to watch

- **Treat every LiteLLM release as untrusted.** Upstream once shipped a release that stole credentials and loaded remote code ([BerriAI/litellm#47826](https://github.com/BerriAI/litellm/issues/47826)), and deleted the tag within hours. Renovate holds LiteLLM releases for three days (`.renovaterc.json5`), which only works on the Docker Hub image (`docker.io/litellm/litellm`): GHCR gives Renovate no release timestamps. Never add an automerge rule for it. Both registries carry the same digest, signed by BerriAI's release workflow; check a new one with:

    ```bash
    cosign verify docker.io/litellm/litellm:<tag> \
      --certificate-identity https://github.com/BerriAI/project-releaser/.github/workflows/release.yml@refs/heads/main \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com
    ```

- **Don't remove the egress policy or the release hold without a replacement.**
- **Remove the `components.postgres/cnpg: init` label** from `litellm/ks.yaml` once the first base backup exists (`just k8s db-backup ai litellm`), so a rebuild restores instead of starting empty.

## Before the first paid provider

The proxy then holds keys that cost money when stolen. Do these, in this order, in the same change as the first provider or before it:

1. **Hostname rules in `litellm-egress`.** Add a `toFQDNs` rule (`matchName: api.<provider>.com`, port 443) per provider host, and a DNS rule (`rules: dns: [{matchPattern: "*"}]`) on the CoreDNS entry, which makes Cilium's DNS proxy learn the addresses. **Remove `autopath` from CoreDNS first** (`kubernetes/apps/kube-system/coredns/app/helm/values.yaml`): with it, CoreDNS answers a pod's search-path lookups for it, and hostname rules then time out. That is a cluster-wide change; check a few apps' name resolution after it.
2. **An alert on blocked egress.** Turn on Hubble's metrics in Cilium (`hubble.metrics.enabled` with at least `drop`, plus its ServiceMonitor) and add a rule that fires when `hubble_drop_total{reason="POLICY_DENIED"}` rises for a pod in `ai`. Without it, a blocked provider and a compromised image trying to phone home both look like nothing at all.
3. **A spend limit on every provider account**, in the provider's own console. It caps what a stolen key can cost, whatever else fails.
4. **A `LiteLLMVirtualKey` per consuming app**, so no app ever holds a provider key or the master key. Put it in the app's own `app/` folder with `proxyNamespace: ai`, `proxyRef: litellm` and only the models it needs; the operator writes the key to a Secret next to it. The app's `ks.yaml` depends on `litellm-operator` (namespace `ai`) for the CRD, not on `litellm`, so a LiteLLM outage doesn't hold back the app's reconciles.

The provider's API key goes in the `litellm` 1Password item (`<PROVIDER>_API_KEY`, which becomes `LITELLM_<PROVIDER>_API_KEY`), and each model references it with `params.apiKeyRef`.

## Operating

```bash
kubectl -n ai get litellmproxy,litellmmodel            # Ready, and the model count
kubectl -n ai logs deploy/litellm
curl -s -H "Authorization: Bearer $KEY" https://litellm.cluster.vwn.io/v1/models
```

- **Admin UI:** log in as `admin` with the master key.
- **After changing `litellm-secret`**, delete the pod once the ExternalSecret has refreshed: the operator doesn't roll the Deployment on Secret changes. `kubectl -n ai delete pod -l app.kubernetes.io/name=litellm`.
- **Add a model:** a `LiteLLMModel` in `app/models/<provider>.yaml`, and the file in `app/kustomization.yaml`. A new host needs a rule in `litellm-egress` first.
