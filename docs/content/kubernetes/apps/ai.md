---
description: LiteLLM, the gateway that apps use to call language models, and the operator that runs it
---

# ai

[LiteLLM](https://github.com/BerriAI/litellm), an OpenAI-compatible gateway in front of the language models, run by home-operations' [litellm-operator](https://github.com/home-operations/litellm-operator). It fronts the llama.cpp servers on the NAS (`docker/nas/10-llama`) and four hosted providers: Anthropic, OpenAI, MiniMax and a ChatGPT subscription.

Manifests: [`kubernetes/apps/ai`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai).

## Apps

| App                | What it does                                                                                       | Notes                                              |
| ------------------ | -------------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| `litellm-operator` | The operator and its CRDs (`LiteLLMProxy`, `LiteLLMModel`, `LiteLLMVirtualKey`, ...)               | Chart defaults only                                |
| `litellm`          | The `LiteLLMProxy`, its models, its egress policy, its route, its Postgres ([postgres](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/README.md)) and its token volume ([kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md)) | `dependsOn` `litellm-operator` for the CRDs, `rook-ceph-cluster` for the volume |

- **In the cluster:** `http://litellm.ai.svc.cluster.local:4000/v1`.
- **Admin UI and API:** `https://litellm.${DOMAIN_CLUSTER}`, on `envoy-internal` only.

## How it fits together

- **The operator renders the proxy.** It turns the `LiteLLMProxy` and every `LiteLLMModel` in the namespace into a ConfigMap (`config.yaml`), a Deployment and a Service, all named `litellm`. A config change rolls the pod through a hash annotation. The route is our own `httproute.yaml`, not the CR's `route` field, like every other app. **It must not be named `litellm`:** with `route` unset, the operator deletes any HTTPRoute named after the proxy on every reconcile, whoever created it, so ours is `litellm-internal`.
- **Models are file-backed** (`store_model_in_db: false`): Git is the only source, and a model added in the Admin UI is gone after the next reconcile.
- **Postgres holds keys, users, teams and spend.** The operator reaches the proxy's admin API with the master key (`apiAccess`) to manage `LiteLLMVirtualKey`s. There is no Dragonfly: one replica needs no shared router state.
- **`litellm-secret`** comes from the 1Password item `litellm`, every field prefixed with `LITELLM_`:

    | Field               | Secret key                  | For                                     |
    | ------------------- | --------------------------- | --------------------------------------- |
    | `MASTER_KEY`        | `LITELLM_MASTER_KEY`        | Admin API and UI; must start with `sk-` |
    | `SALT_KEY`          | `LITELLM_SALT_KEY`          | Encrypts the credentials in the database |
    | `ANTHROPIC_API_KEY` | `LITELLM_ANTHROPIC_API_KEY` | `anthropic/` models                     |
    | `MINIMAX_API_KEY`   | `LITELLM_MINIMAX_API_KEY`   | `minimax/` models                       |
    | `OPENAI_API_KEY`    | `LITELLM_OPENAI_API_KEY`    | `openai/` models                        |

    **Never change the salt key once the database holds data.** A model names its key with `params.apiKeyRef`.

- **The ChatGPT login is a file, not a secret.** `chatgpt/` models sign in to a ChatGPT subscription with OpenAI's device login. The proxy keeps the result in `/app/tokens/chatgpt/auth.json` (`CHATGPT_TOKEN_DIR`), on the `litellm` volume, and rewrites it on every token refresh. The refresh token works only once, so a copy in 1Password would be stale after the first refresh: the volume and its hourly backup are the only copies. [Operating](#operating) has the login.
- **The token volume is `ReadWriteOnce`**, and the operator's Deployment rolls out with a surge pod (it has no `strategy` field). A required `podAffinity` on the proxy's own labels keeps the new pod on the old pod's node, where the volume can attach; anywhere else it would wait on a Multi-Attach error. With no proxy pod running (first start, a drain) the scheduler places it anywhere. `fsGroup: 65532` makes the volume writable for the image's user, and the backup mover runs as the same user.
- **The pod gets no service account token** (`automountServiceAccountToken: false`): it never talks to the Kubernetes API, so a compromised image can't either.
- **`LITELLM_OFFLINE_MODE`** makes LiteLLM use its bundled model cost map and skip every fetch of its own (cost map, Admin UI news and release check, HIBP, tokenizers). **`CHECKPOINT_DISABLE`** stops the Prisma CLI's version check and telemetry at startup. With both, the proxy only ever connects to what its config names, which is what the egress policy relies on.
- **`trusted_proxy_ranges`** is the pod network: Envoy appends the client's address to `X-Forwarded-For`, and the Admin UI's login throttle uses it.

## Models

One file per provider in [`app/models`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/app/models), each model named `<provider>/<model>`.

### NAS

Through the NAS's Traefik with the `openai/` provider. llama.cpp loads one model at a time (`--models-max 1`), so the first request for a model that isn't loaded waits for it to load.

| Model                           | Server                  | Notes                                     |
| ------------------------------- | ----------------------- | ----------------------------------------- |
| `nas/Qwen3.6-35B-A3B`           | `llama.${DOMAIN_APP}`      | Vision; reasoning off                     |
| `nas/Qwen3.6-35B-A3B-Thinking`  | `llama.${DOMAIN_APP}`      | Same weights, reasoning on                |
| `nas/Qwen3.8-27B`               | `llama.${DOMAIN_APP}`      |                                           |
| `nas/GLM-OCR`                   | `llama.${DOMAIN_APP}`      | OCR; 16K context                          |
| `nas/harrier-oss-v1-0.6b`       | `embeddings.${DOMAIN_APP}` | Embeddings                                |

`maxInputTokens` is each preset's `ctx-size` in `docker/nas/10-llama/config/`. Change both together.

### Hosted

| Model                                                                  | Billed to                | Notes                                                                 |
| ---------------------------------------------------------------------- | ------------------------ | --------------------------------------------------------------------- |
| `anthropic/claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5`   | Anthropic API, per token |                                                                       |
| `openai/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`                      | OpenAI API, per token    | `temperature` dropped: the GPT-6 models reject it                     |
| `openai/text-embedding-3-small`                                        | OpenAI API, per token    | Embeddings                                                            |
| `minimax/MiniMax-M3`, `MiniMax-M3.1-Flash`                             | MiniMax API, per token   | `reasoning_split`; cache points on the system prompt and last message |
| `chatgpt/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`                     | ChatGPT subscription     | Logged as $0; counts against the plan's usage limits                  |

- **The hosted models carry no `info`.** LiteLLM's bundled model map has their context sizes, capabilities and prices, and the Admin UI's spend comes from it. A model the map doesn't know needs its `info` set by hand, as the NAS models have, and its prices (`params.additional.input_cost_per_token` and the like) for spend to count. The map is `litellm/model_prices_and_context_window_backup.json` in the image.
- **`openai/` and `chatgpt/` reach the same models through different doors.** `openai/` is OpenAI's API, paid per token with an API key. `chatgpt/` is the ChatGPT subscription, through the Codex backend at `chatgpt.com` that OpenAI's Codex CLI uses: a flat monthly fee with rolling and weekly limits instead of a bill. The prefix decides which one pays. The Codex backend adds its own system prompt, ignores `response_format` and output-token limits, and has no embeddings, so an app that needs structured output, embeddings or predictable limits uses `openai/`.

## Network

`litellm-egress` is a deliberate exception to the cluster's no-NetworkPolicies rule (see `CLAUDE.md`). It is egress-only: the gateway, Prometheus and the operator still reach the proxy. The proxy may connect to:

| Destination           | Port     | Why                                              |
| --------------------- | -------- | ------------------------------------------------ |
| CoreDNS (`kube-dns`)  | 53       | Name lookups                                     |
| `litellm-postgres`    | 5432     | Its database                                     |
| `10.10.2.100/32`      | 443      | Traefik on the NAS, in front of llama.cpp        |
| `api.anthropic.com`   | 443      | `anthropic/`                                     |
| `api.minimax.io`      | 443      | `minimax/`                                       |
| `api.openai.com`      | 443      | `openai/`                                        |
| `chatgpt.com`         | 443      | `chatgpt/`: the Codex backend                    |
| `auth.openai.com`     | 443      | `chatgpt/`: the device login and token refreshes |

- **Hostnames are allowed through Cilium's DNS proxy.** The `dns` rule on the CoreDNS entry sends the proxy's lookups through it, and Cilium then allows the addresses an allowed name resolved to. That is why CoreDNS runs without `autopath` (see [kube-system](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)).
- **Everything else is dropped**, and the request times out in LiteLLM. `CiliumEgressPolicyDenied` fires on every drop, naming the pod and the destination; `hubble observe --namespace ai --verdict DROPPED` shows them live.
- **A new destination needs a rule here first:** a provider host, an MCP server, Traefik moving to another address.

## Provider keys

The proxy holds keys that cost money when stolen.

- **Every API key has a spend limit in its provider's console** (Anthropic, OpenAI, MiniMax). It caps what a stolen key can cost, whatever else fails. A new provider gets one before its key goes into 1Password.
- **Apps get a `LiteLLMVirtualKey` each**, never a provider key or the master key. Put it in the app's own `app/` folder with `proxyNamespace: ai`, `proxyRef: litellm` and only the models it needs; the operator writes the key to a Secret next to it. The app's `ks.yaml` depends on `litellm-operator` (namespace `ai`) for the CRD, not on `litellm`, so a LiteLLM outage doesn't hold back the app's reconciles.

## What to watch

- **Treat every LiteLLM release as untrusted.** Upstream once shipped a release that stole credentials and loaded remote code ([BerriAI/litellm#47826](https://github.com/BerriAI/litellm/issues/47826)), and deleted the tag within hours. Renovate holds LiteLLM releases for three days (`.renovaterc.json5`), which only works on the Docker Hub image (`docker.io/litellm/litellm`): GHCR gives Renovate no release timestamps. Never add an automerge rule for it. Both registries carry the same digest, signed by BerriAI's release workflow; check a new one with:

    ```bash
    cosign verify docker.io/litellm/litellm:<tag> \
      --certificate-identity https://github.com/BerriAI/project-releaser/.github/workflows/release.yml@refs/heads/main \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com
    ```

- **Don't remove the egress policy, its alert or the release hold without a replacement.**

## Operating

```bash
kubectl -n ai get litellmproxy,litellmmodel            # Ready, and the model count
kubectl -n ai logs deploy/litellm
curl -s -H "Authorization: Bearer $KEY" https://litellm.cluster.vwn.io/v1/models
```

- **Admin UI:** log in as `admin` with the master key.
- **After changing `litellm-secret`**, delete the pod once the ExternalSecret has refreshed: the operator doesn't roll the Deployment on Secret changes. `kubectl -n ai delete pod -l app.kubernetes.io/name=litellm`.
- **Add a model:** a `LiteLLMModel` in `app/models/<provider>.yaml`, and the file in `app/kustomization.yaml`. A new host needs a rule in `litellm-egress` first, and a new provider's key a field in the `litellm` item.
- **Log in to ChatGPT** the first time, and again when the logs say `ChatGPT refresh token failed, re-login required`. Until then `chatgpt/` requests fail with `There are no healthy deployments`. The device login runs in the proxy pod and writes `auth.json` straight to the volume:

    ```bash
    kubectl -n ai exec -it deploy/litellm -- python -c \
      "from litellm.llms.chatgpt.authenticator import Authenticator; Authenticator().get_access_token()"
    ```

    It prints a URL and a code: open the URL, sign in to the ChatGPT account and enter the code. The proxy reads the file on the next request.
