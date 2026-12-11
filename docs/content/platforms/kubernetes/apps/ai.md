---
description: LiteLLM, the gateway that apps use to call language models, and the operator that runs it
---

# ai

[LiteLLM](https://github.com/BerriAI/litellm), an OpenAI-compatible gateway in front of the language models, run by home-operations' [litellm-operator](https://github.com/home-operations/litellm-operator). It fronts the llama.cpp servers on the NAS (`docker/nas/10-llama`) and five hosted providers: Anthropic, OpenAI, Google (Gemini), MiniMax and a ChatGPT subscription, plus TypeSafe's [decision model](#decision-model) Jev. It is also the one endpoint for the cluster's [MCP servers](#mcp-servers).

Manifests: [`kubernetes/apps/ai`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai).

## Apps

| App                | What it does                                                                                       | Notes                                              |
| ------------------ | -------------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| `hermes`           | [Hermes](#hermes), an agent that runs all the time: chat, scheduled jobs, memory and a shell, on LiteLLM's models and MCP servers | `dependsOn` `litellm-operator` for its key's CRD, `rook-ceph-cluster` for its volume ([kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md)) |
| `litellm-operator` | The operator and its CRDs (`LiteLLMProxy`, `LiteLLMModel`, `LiteLLMVirtualKey`, ...)               | Chart defaults only                                |
| `litellm`          | The `LiteLLMProxy`, its models, its egress policy, its route, its Postgres ([postgres](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/postgres/README.md)), its Dragonfly ([dragonfly](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/dragonfly/README.md)) and its token volume ([kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md)) | `dependsOn` `litellm-operator` for the CRDs, `rook-ceph-cluster` for the volume |
| `signal-cli`       | The [Signal](#signal) daemon Hermes chats through, with Hermes' own number                         | `dependsOn` `rook-ceph-cluster` for its volume ([kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md)), which holds the account's keys |
| `litellm-mcp`      | The [MCP servers](#mcp-servers), the teams that may use them, and the `claude-code` key. A second Kustomization in `litellm/ks.yaml`, path `litellm/mcp` | `dependsOn` `litellm-operator` for the CRDs |

- **In the cluster:** `http://litellm.ai.svc.cluster.local:4000/v1`.
- **Admin UI and API:** `https://litellm.${DOMAIN_CLUSTER}`, on `envoy-internal` only.

## How it fits together

- **The operator renders the proxy.** It turns the `LiteLLMProxy` and every `LiteLLMModel` in the namespace into a ConfigMap (`config.yaml`), a Deployment and a Service, all named `litellm`. A config change rolls the pod through a hash annotation. The route is our own `httproute.yaml`, not the CR's `route` field, like every other app. **It must not be named `litellm`:** with `route` unset, the operator deletes any HTTPRoute named after the proxy on every reconcile, whoever created it, so ours is `litellm-internal`. Homepage finds a route's pods by its name, so the route sets `gethomepage.dev/pod-selector` to the proxy's labels.
- **Models are file-backed** (`store_model_in_db: false`): Git is the only source, and a model added in the Admin UI is gone after the next reconcile.
- **Postgres holds keys, users, teams and spend.** The operator reaches the proxy's admin API with the master key (`apiAccess`) to manage `LiteLLMVirtualKey`s.
- **Dragonfly (`litellm-dragonfly`) is the response cache and the router's state.** `cache: true` answers a request identical to an earlier one (same model, messages and parameters) from the cache, without calling the model or counting spend; a client skips it per request with `cache: {"no-cache": true}`. The router keeps its rate-limit, cooldown and usage counters there too, so they outlive a proxy restart. The cache holds prompts and answers, and the cluster has no default-deny, so the instance has a password (the component's `authentication`): `DRAGONFLY_PASSWORD`, which the `litellm-dragonfly` ExternalSecret hands to Dragonfly as `litellm-dragonfly-secret` and the proxy reads from `litellm-secret`. Dragonfly serves `/metrics` without it, so its PodMonitor needs none. `litellm` health-checks it next to the proxy and Postgres, so a Dragonfly that never turns Ready fails the Kustomization.
- **A failed model call is retried 3 times, and a provider that sends nothing for 10 minutes fails it** (`routerSettings`: `num_retries: 3`, `timeout: 600`). LiteLLM's defaults are 2 retries and 6000 seconds, which let a hung provider hold a request for 100 minutes. The timeout is a wait for data, not a total: a streamed answer runs as long as chunks keep coming, but a non-streamed one must arrive whole within 10 minutes.
- **`litellm-secret`** comes from the 1Password item `litellm`, every field prefixed with `LITELLM_`:

    | Field               | Secret key                  | For                                     |
    | ------------------- | --------------------------- | --------------------------------------- |
    | `MASTER_KEY`        | `LITELLM_MASTER_KEY`        | Admin API and UI; must start with `sk-` |
    | `SALT_KEY`          | `LITELLM_SALT_KEY`          | Encrypts the credentials in the database |
    | `ANTHROPIC_API_KEY` | `LITELLM_ANTHROPIC_API_KEY` | `anthropic/` models                     |
    | `MINIMAX_API_KEY`   | `LITELLM_MINIMAX_API_KEY`   | `minimax/` models                       |
    | `OPENAI_API_KEY`    | `LITELLM_OPENAI_API_KEY`    | `openai/` models                        |
    | `GEMINI_API_KEY`    | `LITELLM_GEMINI_API_KEY`    | `gemini/` models: a Google AI Studio key on a Cloud project with billing |
    | `TYPESAFE_API_KEY`  | `LITELLM_TYPESAFE_API_KEY`  | `typesafe/` models                      |
    | `CONTEXT7_API_KEY`  | `LITELLM_CONTEXT7_API_KEY`  | The `context7` MCP server               |
    | `KAGI_API_KEY`      | `LITELLM_KAGI_API_KEY`      | The `kagi` MCP server                   |
    | `DRAGONFLY_PASSWORD` | `LITELLM_DRAGONFLY_PASSWORD` | `litellm-dragonfly`'s password; also `password` in `litellm-dragonfly-secret` |
    | `OIDC_CLIENT_ID`    | `LITELLM_OIDC_CLIENT_ID`    | The Admin UI's [Pocket ID login](#admin-ui-login) |
    | `OIDC_CLIENT_SECRET` | `LITELLM_OIDC_CLIENT_SECRET` | The same                              |

    **Never change the salt key once the database holds data.** A model names its key with `params.apiKeyRef`.

- **The ChatGPT login is a file, not a secret.** `chatgpt/` models sign in to a ChatGPT subscription with OpenAI's device login. The proxy keeps the result in `/app/tokens/chatgpt/auth.json` (`CHATGPT_TOKEN_DIR`), on the `litellm` volume, and rewrites it on every token refresh. The refresh token works only once, so a copy in 1Password would be stale after the first refresh: the volume and its hourly backup are the only copies. [Operating](#operating) has the login.
- **The token volume is `ReadWriteOnce`**, and the operator's Deployment rolls out with a surge pod (it has no `strategy` field). A required `podAffinity` on the proxy's own labels keeps the new pod on the old pod's node, where the volume can attach; anywhere else it would wait on a Multi-Attach error. With no proxy pod running (first start, a drain) the scheduler places it anywhere. `fsGroup: 65532` makes the volume writable for the image's user, and the backup mover runs as the same user.
- **The pod gets no service account token** (`automountServiceAccountToken: false`): it never talks to the Kubernetes API, so a compromised image can't either.
- **`LITELLM_OFFLINE_MODE`** makes LiteLLM use its bundled model cost map and skip every fetch of its own (cost map, Admin UI news and release check, HIBP, tokenizers). **`CHECKPOINT_DISABLE`** stops the Prisma CLI's version check and telemetry at startup. With both, the proxy only ever connects to what its config names, which is what the egress policy relies on.
- **The Admin UI logs in through Pocket ID only.** See [Admin UI login](#admin-ui-login).
- **`trusted_proxy_ranges`** is the pod network: Envoy appends the client's address to `X-Forwarded-For`, and the Admin UI's login throttle uses it. MCP has its own copy of the setting, `mcp_trusted_proxy_ranges`; see [Who may call which servers](#who-may-call-which-servers).

## Models

One folder per provider in [`app/models`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/app/models) (`anthropic`, `chatgpt`, `gemini`, `minimax`, `nas`, `openai`, `typesafe`), one file per model, each model named `<provider>/<model>`.

### NAS

Through the NAS's Traefik with the `openai/` provider. The chat server keeps two models loaded (`--models-max 2`), so a request for a third waits for it to load and evicts the least recently used one.

| Model                           | Server                  | Notes                                     |
| ------------------------------- | ----------------------- | ----------------------------------------- |
| `nas/Qwen3.6-35B-A3B`           | `llama.${DOMAIN_APP}`      | Vision; reasoning off                     |
| `nas/Qwen3.6-35B-A3B-Thinking`  | `llama.${DOMAIN_APP}`      | Same weights, reasoning on                |
| `nas/Qwen3.8-27B`               | `llama.${DOMAIN_APP}`      |                                           |
| `nas/GLM-OCR`                   | `llama.${DOMAIN_APP}`      | OCR; 16K context                          |
| `nas/harrier-oss-v1-0.6b`       | `embeddings.${DOMAIN_APP}` | Embeddings                                |

- **The chat models answer Responses API requests through LiteLLM** (`use_chat_completions_api: true` in `params.additional`). LiteLLM turns each request into a chat completion instead of passing it on: llama.cpp's own Responses API rejects `previous_response_id`, which the Admin UI's chat sends from the second message on.
- **A follow-up in the Admin UI's chat starts without the earlier turns.** LiteLLM rebuilds them from its spend logs, and those hold no prompts or answers (`store_prompts_in_spend_logs` is off), so the model gets only the new message. Start a new chat per question, or use a client that sends the whole conversation.

`maxInputTokens` is each preset's `ctx-size` in `docker/nas/10-llama/config/`, and so is `maxOutputTokens` for a chat model, unless the preset caps replies with `n-predict` (`GLM-OCR`). Change them together. Left out, LiteLLM takes the output limit from the server's `/v1/models`, whose `context_length` is the model's training context (262,144 for the Qwen models), not the `ctx-size` it was loaded with.

### Hosted

| Model                                                                              | Billed to                | Notes                                                                 |
| ---------------------------------------------------------------------------------- | ------------------------ | --------------------------------------------------------------------- |
| `anthropic/claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5`               | Anthropic API, per token |                                                                       |
| `openai/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`, `gpt-6.2-astra`, `gpt-6.2-sol`  | OpenAI API, per token    | `temperature` dropped: the GPT-6 models reject it                     |
| `openai/text-embedding-3-small`                                                    | OpenAI API, per token    | Embeddings                                                            |
| `minimax/MiniMax-M4`, `MiniMax-M3`, `MiniMax-M3.1-Flash`                           | MiniMax API, per token   | `reasoning_split`; cache points on the system prompt and last message |
| `gemini/gemini-4-carbon`, `gemini-4-neon`                                          | Gemini API, per token    | Prompts aren't used to train Google's models: see [Gemini](#gemini)   |
| `chatgpt/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`, `gpt-6.2-astra`, `gpt-6.2-sol` | ChatGPT subscription     | Logged as $0; counts against the plan's usage limits                  |

- **A hosted model's `info` holds only what LiteLLM's bundled model map gets wrong or lacks.** The map (`litellm/model_prices_and_context_window_backup.json` in the image) fills in every field left out, prices included, and the Admin UI's spend comes from it. Check a value at the provider before adding it, and check the map before adding a price. A model the map doesn't know at all needs its `info` and prices set by hand, as the NAS models do.
    - **`maxInputTokens` caps a model below the provider's long-context price tier.** `anthropic/claude-haiku-5-5` stops at 100,000 tokens, where Anthropic's price goes up 5×. `openai/gpt-6*` stop at 272,000, where OpenAI starts billing the whole prompt at double the input rate (its limit is 922,000). `minimax/MiniMax-M3` stops at 512,000, where MiniMax doubles its prices. A longer request fails with `ContextWindowExceededError` and never reaches the provider. To allow a longer context for one model, raise its `maxInputTokens` to the provider's limit; the map already has the higher tier's prices. Sonnet, Opus, `MiniMax-M4`, `MiniMax-M3.1-Flash`, the Gemini models and `chatgpt/` have no such tier, so they have no cap.
- **The router refuses a request longer than the model's `maxInputTokens`** (`enable_pre_call_checks`). Before sending, it counts the messages, the Responses API's input and instructions, the tool definitions and Anthropic's `system` block. Without the setting, `maxInputTokens` is only a label and LiteLLM sends the request anyway.
    - **The count is an estimate.** LiteLLM uses its own tokenizer for each model family, not the provider's, so a request just under a cap can still land just over the provider's threshold.
    - **For the NAS models it catches only a prompt over `ctx-size`.** `ctx-size` holds the prompt and the reply together, so a prompt close to it still gets a reply cut short by llama.cpp.
- **A GPT-6 chat request goes through the Responses API when it needs to.** LiteLLM decides per request: a request with tools and reasoning on, a reasoning summary or tool search goes through `/v1/responses`, and anything else through Chat Completions. OpenAI's Luna and Sol only call tools while reasoning through the Responses API. `mode: responses` in `info` would send every request that way; it isn't set. `chatgpt/` always uses the Responses API.
- **Models LiteLLM's map doesn't know yet carry their own `info` and prices:** `MiniMax-M4`, from MiniMax's model and pricing pages. Remove them once a LiteLLM release lists the model. `gemini-4-carbon` is in the map, but with the wrong prices ($2/$10 per 1M instead of Google's $4/$20) and the long-decode output limit (1,048,576) instead of the usual 65,536, so it sets those. `gemini-4-neon` has the same output limit in the map, so it sets `maxOutputTokens` too.
- **`openai/` and `chatgpt/` reach the same models through different doors.** `openai/` is OpenAI's API, paid per token with an API key. `chatgpt/` is the ChatGPT subscription, through the Codex backend at `chatgpt.com` that OpenAI's Codex CLI uses: a flat monthly fee with rolling and weekly limits instead of a bill. The prefix decides which one pays. The Codex backend adds its own system prompt, ignores `response_format` and output-token limits, and has no embeddings, so an app that needs structured output, embeddings or predictable limits uses `openai/`.

### Gemini

The `gemini/` models use the Gemini Developer API (`generativelanguage.googleapis.com`) with a key from [Google AI Studio](https://aistudio.google.com/apikey), stored as `GEMINI_API_KEY` in the `litellm` item. Google's [Gemini API terms](https://aistudio.google.com/docs/terms) split use into paid and unpaid:

- **Unpaid:** Google may use prompts and answers to improve its products, and people may read them.
- **Paid:** a key on a Cloud project with an active billing account. Prompts and answers aren't used to improve Google's products. Google logs them for a limited time, only to detect abuse.
- **From the EEA, Switzerland and the UK, the paid terms apply to unpaid use too.** Keep the key's project on billing anyway, so the data terms don't depend on where a request comes from.

Gemini 4 has no long-context price tier, so the models have no `maxInputTokens` cap.

### Decision model

`typesafe/jev-1.14.0` is TypeSafe's Jev, a "System One" model: it writes no text, but answers typed questions about an input (yes or no, a choice, a score) with calibrated probabilities. TypeSafe's API (`api.typesafe.ai`) bills it per input token; the output is free.

- **It isn't a chat model.** A client calls `POST /v1/systemone` (TypeSafe's format: a `state` and named `questions`) or `POST /v1/decisions` (OpenAI's style), not `/chat/completions`. Images need the header `TypeSafe-Danger-Zone-Images: true`; without it the proxy refuses the request before TypeSafe sees it.
- **The model is pinned, and the alias is `typesafe/jev`.** Its answers are probabilities, so a new version can shift any threshold set on them. `jev-latest` would move without a commit; the alias moves through a Renovate pull request like the others.
- **No `info`:** the bundled model map has it (`mode: evaluation`, 65,536 input tokens, its price).

### Aliases

Each hosted model family has a version-less alias that points at its newest model we run, so a client set to `openai/astra` moves on when the alias does. They're `model_group_alias` in the `LiteLLMProxy`'s `routerSettings`:

| Alias                                          | Points at                                       |
| ---------------------------------------------- | ----------------------------------------------- |
| `anthropic/opus`, `anthropic/sonnet`, `anthropic/haiku` | `claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5` |
| `openai/astra`, `openai/luna`, `openai/sol`    | `gpt-6.2-astra`, `gpt-6-luna`, `gpt-6.2-sol`    |
| `chatgpt/astra`, `chatgpt/luna`, `chatgpt/sol` | the same, through the ChatGPT subscription      |
| `gemini/carbon`, `gemini/neon`                 | `gemini-4-carbon`, `gemini-4-neon`              |
| `minimax/minimax`, `minimax/minimax-flash`     | `MiniMax-M4`, `MiniMax-M3.1-Flash`              |
| `typesafe/jev`                                 | `jev-1.14.0`                                    |

- **A version-less provider ID isn't an alias for the newest model.** OpenAI's `gpt-6-astra` is GPT-6 Astra itself (it tracks that model's snapshots), not 6.2.
- **A key lists the alias, not the model.** A key or team whose `models` names only `openai/astra` may call the alias but not `openai/gpt-6.2-astra` or any other version. A client that has to stay on one model, for its budget or its behaviour, lists that model instead: `hermes` names `MiniMax-M3`, which costs less than `MiniMax-M4`.
- **Renovate opens a pull request when a newer model of a family appears** in [LiteLLM's model map](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json) (the `custom.litellm-models` datasource in `.renovaterc.json5`). Each alias carries a `# renovate:` comment with a versioning regex that matches only its family and provider. The pull request only moves the alias. Before merging it, add the new model's `LiteLLMModel` with its limits and prices, and compare its price with the old one: newer isn't always cheaper (`MiniMax-M4` costs more than `MiniMax-M3`). Until the model exists, every request to the alias fails.
- **A model the map doesn't list yet gets no pull request.** MiniMax-M4 isn't in it, so `minimax/minimax` was moved by hand.

## Network

`litellm-egress` is the proxy's egress allowlist (see [network policies](../network-policies.md)). It is egress-only: the gateway, Prometheus and the operator still reach the proxy. The proxy may connect to:

| Destination           | Port     | Why                                              |
| --------------------- | -------- | ------------------------------------------------ |
| CoreDNS (`kube-dns`)  | 53       | Name lookups                                     |
| `litellm-postgres`    | 5432     | Its database                                     |
| `litellm-dragonfly`   | 6379     | Its response cache and router state              |
| `10.10.2.100/32`      | 443      | Traefik on the NAS, in front of llama.cpp        |
| `api.anthropic.com`   | 443      | `anthropic/`                                     |
| `api.minimax.io`      | 443      | `minimax/`                                       |
| `api.openai.com`      | 443      | `openai/`                                        |
| `api.typesafe.ai`     | 443      | `typesafe/`                                      |
| `chatgpt.com`         | 443      | `chatgpt/`: the Codex backend                    |
| `generativelanguage.googleapis.com` | 443 | `gemini/`                          |
| `auth.openai.com`     | 443      | `chatgpt/`: the device login and token refreshes |
| MCP server pods       | 3000     | The operator-run [MCP servers](#mcp-servers) (`app.kubernetes.io/component: mcp-server`) |
| `kguardian-llm-bridge` | 8080    | The `kguardian` MCP server, in `observability`   |
| `mcp.context7.com`    | 443      | The `context7` MCP server                        |
| `mcp.kagi.com`        | 443      | The `kagi` MCP server                            |
| `envoy-external` pods | 10443    | Pocket ID, for the Admin UI login: the token and userinfo calls |

- **Hostnames are allowed through Cilium's DNS proxy.** The `dns` rule on the CoreDNS entry sends the proxy's lookups through it, and Cilium then allows the addresses an allowed name resolved to. That is why CoreDNS runs without `autopath` (see [kube-system](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)).
- **Pocket ID is reached through the gateway, not by name.** In the cluster, `${DOMAIN_ID}` resolves to the `envoy-external` LoadBalancer address (external-dns-unifi writes it to the LAN DNS), and Cilium translates that address to the gateway's pods, on the listener's container port 10443, before the policy sees it. A `toFQDNs` rule for it would never match. The rule lets the proxy reach every route on `envoy-external`, all of them public anyway.
- **Everything else is dropped**, and the request times out in LiteLLM. `CiliumEgressPolicyDenied` fires on every drop, naming the pod and the destination; `just k8s cilium drops ai` shows them as they happen.
- **A new destination needs a rule here first:** a provider host, a hosted MCP server, Traefik moving to another address.

## MCP servers

The proxy serves every MCP server at one endpoint, `https://litellm.${DOMAIN_CLUSTER}/mcp/`, so a client needs one URL and one key. Its tools appear as `<server>-<tool>`. The servers and teams are in [`litellm/mcp`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/mcp), one folder each.

| Server          | Runs                                                                                    | Reaches                           | Access                                                                                                 |
| --------------- | --------------------------------------------------------------------------------------- | --------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `flux`          | [flux-operator-mcp](https://fluxoperator.dev/docs/mcp/) `--read-only`, pod `flux-mcp`     | the Kubernetes API                | Service account `flux-mcp`: `view` plus `flux-mcp-read`. No Secrets, no exec, no writes                 |
| `flux_operate`  | the same image without `--read-only`, pod `flux-operate-mcp`                            | the Kubernetes API                | Service account `flux-operate-mcp`: the same reading, plus the few fixes in [Flux write access](#flux-write-access) |
| `kubectl`       | [kubectl-mcp-server](https://github.com/rohitg00/kubectl-mcp-server) `--read-only`, pod `kubectl-mcp` | the Kubernetes API      | Service account `kubectl-mcp`: `view` plus `flux-mcp-read`, as `flux`. `--read-only` hides every write tool, and the role couldn't do them anyway |
| `alertmanager`  | [alertmanager-mcp-server](https://github.com/ntk148v/alertmanager-mcp-server), pod `alertmanager-mcp` | Alertmanager, in `observability` | Read-only: alerts, alert groups, silences and receivers. `allowed_tools` hides its silence and alert writes, and its policy lets only `GET` reach Alertmanager, which has no login of its own |
| `home_assistant` | [ha-mcp](https://github.com/homeassistant-ai/ha-mcp), pod `home-assistant-mcp`          | Home Assistant, `${HOME_ASSISTANT_LAN_HOST}:8123` | Full control: whatever the Home Assistant user behind its token may do, devices and configuration included |
| `home_assistant_read` | the same image with `READ_ONLY_MODE=true`, pod `home-assistant-read-mcp` | Home Assistant, `${HOME_ASSISTANT_LAN_HOST}:8123` | Read-only, with the same token: ha-mcp hides every tool that could write and blocks the write actions of the mixed ones when called. The token could still write, so the server is the limit, not Home Assistant |
| `kubesearch`    | [kubesearch-mcp](https://github.com/perfectra1n/kubesearch-mcp), pod `kubesearch-mcp`   | GitHub                            | Public data only: kubesearch.dev's databases and clones of public repositories                        |
| `unifi_network` | [unifi-network-mcp](https://github.com/sirkirby/unifi-network-mcp), pod `unifi-network-mcp` | the gateway, `10.10.0.1:443`      | Reads and writes, as the gateway's local account in its Secret. Every write category is open; its [policy gates](#unifi-policy-gates) narrow that |
| `kguardian`     | kguardian's llm-bridge, in [observability](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md) | kguardian's broker | Read-only: the pod traffic and syscalls kguardian has observed, and the network policies and seccomp profiles it generates from them. Nothing is applied |
| `context7`      | hosted, `mcp.context7.com`                                                              |                                   | `CONTEXT7_API_KEY` from the `litellm` item                                                              |
| `kagi`          | hosted, `mcp.kagi.com`                                                                  |                                   | `KAGI_API_KEY` from the `litellm` item. Kagi's Search API is billed per call, apart from a Kagi subscription |

- **The operator runs a server with a `workload`** as a Deployment and a Service named after the `LiteLLMMCPServer`, on port 3000, and registers it in the proxy through the admin API: the servers live in the database, not in `config.yaml`, and their tokens are encrypted with the salt key. Unlike the route, it deletes only the objects it owns.
- **Who may call what is set per team.** A key gets the MCP servers of its team; a model list of `no-default-models` matches no model, so a key on such a team can call tools but no model.

    | Team          | Servers                          | Models                                       | Key                                                       |
    | ------------- | -------------------------------- | -------------------------------------------- | --------------------------------------------------------- |
    | `claude-code` | `alertmanager`, `context7`, `flux`, `home_assistant`, `kguardian`, `kubectl`, `kubesearch`, `unifi_network` | none (`no-default-models`)                   | `claude-code`, Secret `claude-code-litellm` (`api-key`)   |
    | `hermes`      | `alertmanager`, `context7`, `flux_operate`, `home_assistant_read`, `kagi`, `kguardian`, `kubectl`, `kubesearch`, `unifi_network` | `chatgpt/luna`, `chatgpt/sol`, `minimax/MiniMax-M3`, `minimax/MiniMax-M3.1-Flash`; $10 per 30 days | `hermes`, Secret `hermes-litellm` (`api-key`), in the [Hermes](#hermes) app's folder |

    `claude-code` gets no `kagi`, which is paid per search while Claude Code has a web search of its own, and no `flux_operate`. `hermes` gets `flux_operate` instead of `flux`: the same reading, so one would only duplicate the other's tools. It gets `home_assistant_read` instead of `home_assistant`: it reads the house, and a change there is the owner's (see [Prompt injection](#prompt-injection)). Its `chatgpt/` aliases are meant as Hermes' default and MiniMax as its fallback, set in Hermes' own model configuration (the team only lists what it may call): the subscription is logged as $0, so it leaves the budget to MiniMax, but it shares the plan's usage limits with everyone else on it.

- **`flux-mcp-read` lists API groups one by one.** RBAC can only add, so a wildcard would include Secrets. It covers every group the cluster serves except `certificates.k8s.io`, `generators.external-secrets.io`, `litellm.home-operations.com`, `flowcontrol.apiserver.k8s.io`, `storagemigration.k8s.io` and `hermes.ai`. A new CRD group is invisible to `flux`, `flux_operate` and `kubectl` until it is added there.
- **Each server pod has a policy in both directions** (see [network policies](../network-policies.md)), named after the server:
    - **In:** only the proxy, on port 3000. Team permissions exist only in LiteLLM, so a pod that called a server directly would get every tool it has; `alertmanager`, `flux`, `flux_operate`, `kubectl`, `home_assistant`, `home_assistant_read` and `kubesearch` have no authentication of their own. Nothing else reaches these pods, `kubectl port-forward` included: test through the proxy. A blocked caller fires `CiliumIngressPolicyDenied`.
    - **Out:** `alertmanager-mcp` only CoreDNS and `GET /api/v2/...` on Alertmanager's port 9093; `flux-mcp`, `flux-operate-mcp` and `kubectl-mcp` only the API server; `home-assistant-mcp` and `home-assistant-read-mcp` only Home Assistant's port 8123, by address; `kubesearch-mcp` CoreDNS and GitHub (`github.com`, `api.github.com`, `*.githubusercontent.com`); `unifi-network-mcp` only CoreDNS and the gateway. A blocked connection fires `CiliumEgressPolicyDenied` like the proxy's.

    `kguardian` isn't run by the operator: it is kguardian's own `/mcp`, on its llm-bridge in `observability`, without authentication (`ai.mcp.auth.allowUnauthenticated`). Its policy, `observability/kguardian-llm-bridge`, admits only the proxy and kguardian's web UI on port 8080, and lets it reach only CoreDNS, kguardian's broker and the proxy.

    The proxy reaches them through its own rule for port 3000, and `kguardian` through one for port 8080. `unifi_network` also requires a bearer token of its own (`UNIFI_NETWORK_MCP_HTTP_AUTH_TOKEN`), which the proxy sends.
- **`unifi-network-mcp-secret`** comes from the 1Password item `unifi-network-mcp`, every field prefixed with `UNIFI_NETWORK_`, the server's own variable names:

    | Field                  | Secret key                           | For                                                                                    |
    | ---------------------- | ------------------------------------ | -------------------------------------------------------------------------------------- |
    | `API_KEY`              | `UNIFI_NETWORK_API_KEY`              | The gateway's API (UniFi Network, Settings > Control Plane > Integrations)             |
    | `MCP_HTTP_AUTH_TOKEN`  | `UNIFI_NETWORK_MCP_HTTP_AUTH_TOKEN`  | The server's own bearer token; at least 32 characters (`openssl rand -hex 32`)        |
    | `USERNAME`             | `UNIFI_NETWORK_USERNAME`             | A local account on the gateway, for the write tools                                    |
    | `PASSWORD`             | `UNIFI_NETWORK_PASSWORD`             | Its password                                                                           |

    Every tool that changes something needs the login; the API key alone only reads. The account's role on the gateway is the outer limit of what the gates can open.

### UniFi policy gates

`unifi-network-mcp` checks a gate before every write, named `UNIFI_POLICY_NETWORK_<CATEGORY>_<ACTION>`, with `CREATE`, `UPDATE` or `DELETE` as the action. Every gate the server has is set in [`litellmmcpserver.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/litellm/mcp/servers/unifi-network/litellmmcpserver.yaml), `"true"` except the categories below that reach past the house, which are `"false"`. Opening or closing a category is a change between the two in Git, for every action it has.

- **A gate not set allows.** The server checks the category's gate, then `UNIFI_POLICY_NETWORK_<ACTION>`, then `UNIFI_POLICY_<ACTION>`, and allows when none is set. A category a new version adds is open until it gets a gate here: the server logs a warning at startup for a gate variable it doesn't know, not for a category without one.
- **`UNIFI_NETWORK_READ_ONLY=true`** refuses every write whatever the gates say, for turning writes off in one line.
- **Writes ask first by default.** A write tool called without `confirm: true` returns a preview of the change; an agent repeats the call to apply it. It is no barrier against an agent, only against a mistaken call.
- **The categories that reach past the house are closed:** `PORT_FORWARDS`, `FIREWALL_POLICIES` (firewall groups and zones too), `NAT_RULES`, `ACL_RULES`, `NETWORKS`, `ROUTES`, `TRAFFIC_ROUTES` and `OON_POLICIES` (both route clients out through a WAN or VPN), `VPN_SERVERS`, `VPN_CLIENTS`, `GATEWAY_SETTINGS` (UPnP, which lets any LAN device open a port forward, and geo-IP filtering) and `SYSTEM` (the IPS and its suppressions, next to backups and mDNS). A change there can expose a service to the internet, route traffic around the gateway's rules or weaken what inspects it. Closed for both teams: make those changes in the UniFi app. Still open, and close to this line: `DNS` (a local record can point a LAN name at an outside address) and `DYNAMIC_DNS`.
- **Close a category by setting its gates to `"false"`, never by deleting them.** A missing gate allows. For the same reason, an action a new version adds to a closed category (a `ROUTES_DELETE`) is open until it gets a `"false"` gate here.
- **The list comes from the image.** To see a new version's gates, read `permission_category` and `permission_action` from `unifi_network_mcp/tools_manifest.json` in it, with `categories.py`'s map from category to name.
- **`home-assistant-mcp-secret`** comes from the 1Password item `home-assistant-mcp`, every field prefixed with `HOMEASSISTANT_`: its field `TOKEN` becomes `HOMEASSISTANT_TOKEN`, a long-lived access token of a Home Assistant user of its own. That user's rights are the server's: an administrator can change the configuration, an ordinary user only control devices. `HOMEASSISTANT_URL` is the plain-HTTP address the gateway's `home-assistant` Backend also uses.
- **The servers that run Python tools don't check for updates**: `FASTMCP_CHECK_FOR_UPDATES=off` on `kubectl` and both Home Assistant servers, and `HA_MCP_DISABLE_UPDATE_CHECK` on both Home Assistant servers. Their policies would drop the call to PyPI. `HA_MCP_DISABLE_SETTINGS_UI` turns off ha-mcp's web settings page, so its configuration stays in Git.
- **`kubesearch`'s reference repositories** (`KUBESEARCH_POOL_REPOS`) are cloned into an `emptyDir` on start, with kubesearch.dev's databases (about 45 MB). A restart downloads them again.

### Flux write access

`flux_operate` runs flux-operator-mcp with its write tools on, for fixing the cluster away from a workstation. The server itself doesn't limit what they do; the cluster does, in two layers in [`servers/flux-operate`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/mcp/servers/flux-operate):

- **The role** (`flux-operate-mcp`) only patches Flux objects, Deployments and StatefulSets, and deletes pods. It can't create anything, and can't delete a Flux object: deleting a Kustomization prunes its whole app, PVCs included.
- **Two admission policies** limit what a patch may change, because RBAC can't. A free patch would be cluster-admin: the Flux controllers deploy whatever a Flux object points at with their own rights, and a Deployment's image runs with that app's Secrets.

    | Policy                          | On                                  | Only this may change                                                                 |
    | ------------------------------- | ----------------------------------- | ------------------------------------------------------------------------------------ |
    | `flux-operate-mcp-flux-objects` | Flux Kustomizations, HelmReleases and sources | `spec.suspend` and the `reconcile.fluxcd.io/*` annotations (reconcile, force, reset) |
    | `flux-operate-mcp-workloads`    | Deployments and StatefulSets        | `spec.replicas`, only downward, and the pod template's `kubectl.kubernetes.io/restartedAt` annotation (a rollout restart) |

    Labels, owner references and finalizers stay as they are. Both match on the service account's user name, `system:serviceaccount:ai:flux-operate-mcp`, so nothing else is affected, and both fail closed.

So the server can reconcile, suspend and resume, scale down and restart, and delete a stuck pod for its controller to recreate. Anything more is refused by the API server, and the refusal names the policy. A tool that needs more belongs in Git, not in a wider role.

Check the policies with server-side dry runs as the service account; admission runs on a dry run too:

```bash
SA=system:serviceaccount:ai:flux-operate-mcp
# allowed
kubectl -n default annotate kustomization homepage --as=$SA --dry-run=server --overwrite \
  reconcile.fluxcd.io/requestedAt="$(date +%s)"
kubectl -n default patch kustomization homepage --as=$SA --dry-run=server --type merge -p '{"spec":{"suspend":true}}'
kubectl -n default patch deployment homepage --as=$SA --dry-run=server --type merge -p '{"spec":{"replicas":1}}'
# denied, naming the policy
kubectl -n default patch kustomization homepage --as=$SA --dry-run=server --type merge -p '{"spec":{"path":"./x"}}'
kubectl -n default patch deployment homepage --as=$SA --dry-run=server --type json \
  -p '[{"op":"replace","path":"/spec/template/spec/containers/0/image","value":"busybox"}]'
kubectl -n default patch deployment homepage --as=$SA --dry-run=server --type merge -p '{"spec":{"replicas":5}}'
```

### Prompt injection

Some servers return text nobody here wrote, and others act on the house and the cluster. A team with both lets that text steer the actions: a web page or a repository can hide instructions for the model ("turn off the alarm", "suspend this Kustomization"), and models sometimes follow them.

| Brings in outside text                                    | Acts                                                          |
| --------------------------------------------------------- | ------------------------------------------------------------- |
| `kagi` (web pages), `kubesearch` (other people's repositories), `context7` (third-party library docs) | `home_assistant` (devices and configuration), `unifi_network` (the network's configuration; the firewall, port forwards, routing and VPN only through the UniFi app), `flux_operate` (reconcile, suspend, scale down, restart, delete a pod) |

Both teams have both kinds, deliberately:

- **`claude-code`** has `kubesearch`, `context7`, `home_assistant` and `unifi_network`. Claude Code asks before each tool call unless it has been allowed, so a person sees the action first. An "always allow" for a `home_assistant` or `unifi_network` tool gives that up.
- **`hermes`** has every server but `home_assistant`, and is meant to run without anyone watching. Its Home Assistant is `home_assistant_read`, so an injected instruction can't switch a device or change the configuration. On the network it can change what the open [policy gates](#unifi-policy-gates) allow (WiFi, clients, devices, DNS), not what reaches past the house. On the cluster, the [admission policies](#flux-write-access) bound it to suspending, scaling down, restarting or deleting pods: enough to take an app offline, not to change what runs.

What limits the damage:

- **Little can be sent out from the cluster.** Every server pod has an egress policy, and so do the proxy and the Hermes pod, so an injection can't send a credential or what a tool read anywhere a policy doesn't name. Hermes' wide exceptions are GitHub and sending Signal messages through `signal-cli` (see [Hermes](#hermes)). The gateway's firewall, port forwards, routing and VPN are outside the cluster, so their [gates](#unifi-policy-gates) are closed: `unifi_network` can't open a way out of, or into, the house.
- **The cluster can't be rewritten.** The `flux_operate` admission policies hold for every request, injected or not; `kubectl` only reads.
- **Only the LAN, the tailnet and the cluster reach the servers that act**, or any server that reveals more than public data. A team key used from anywhere else doesn't see them; see [Who may call which servers](#who-may-call-which-servers).
- **Home Assistant is as safe as its user** for `claude-code`'s `home_assistant`. The token's user decides what an injected instruction can reach: an ordinary user keeps the configuration out of reach, though devices still answer. `home_assistant_read` uses the same token, so for Hermes ha-mcp's read-only mode is the limit.

**The `hermes` team keeps both kinds, and the risk is accepted:** an injected instruction in what `kagi`, `kubesearch` or `context7` return can make Hermes change the network's open categories or nudge the cluster, with nobody approving the step; the house itself it can only read. It is accepted for an agent that needs to look things up to do ops work. What limits it is the list above; the ways to close it are below.

Hermes adds risks of its own, accepted with it:

- **It has a shell in its own pod.** Injected text can run commands there, not only call tools, so `hermes-egress` is what holds: LiteLLM, Pocket ID, `models.dev`, Hermes' catalogs, and GitHub for installing tools with mise, no other web access. GitHub is also a place an injection that brings its own token could push data to.
- **Its LiteLLM key is readable from that shell**: the named profiles read it as a file. The key reaches only the proxy, which is on `envoy-internal`, not the internet.
- **Whoever signs in to its UI gets the whole agent**, shell and key included. Its Pocket ID client goes to the admin group only.
- **A second, read-only key for it protects little** while the key it uses for its work can change the network: an injection steers the agent, not the key.

To close it rather than limit it, give a team that acts no server that brings in outside text (drop `kagi`, `kubesearch` and `context7` from `hermes`), or close the remaining UniFi write gates as well (`UNIFI_NETWORK_READ_ONLY=true` on a second, read-only UniFi server for `hermes`).

### Who may call which servers

**A server is internal unless everything it returns is public anyway.** Read-only is not enough: logs, ConfigMaps and the cluster's traffic map are worth having to anyone holding a leaked team key on another network. An internal server has `available_on_public_internet: false` (in `params`), and LiteLLM then serves it only to a caller whose address is in `mcp_internal_ip_ranges`, on top of the team check. A caller from anywhere else gets the team's other servers, and the internal ones are left out of its tool list rather than refused.

| Server                                            | Available                | Why                                                                                |
| ------------------------------------------------- | ------------------------ | ---------------------------------------------------------------------------------- |
| `flux_operate`, `home_assistant`, `unifi_network` | Internal only            | They act on the cluster, the house and the network                                 |
| `home_assistant_read`                             | Internal only            | Who is home, when, and what every device is doing                                  |
| `flux`, `kubectl`                                 | Internal only            | Pod logs, ConfigMaps, environment values and every workload: a map of the cluster  |
| `kguardian`                                       | Internal only            | Who talks to whom, and each pod's syscalls                                         |
| `alertmanager`                                    | Internal only            | What is broken right now, and what has been silenced                               |
| `context7`, `kagi`, `kubesearch`                  | Anywhere the key is used | Public data only: library docs, web search, public repositories and kubesearch.dev |

- **`mcp_internal_ip_ranges`** is `10.10.0.0/24` (the LAN, where Claude Code runs) and `10.42.0.0/16` (the pod network). It replaces LiteLLM's default, every private range, so the IoT, guest and other VLANs are outside it.
- **The tailnet arrives as the pod network.** The Tailscale `subnet-router` Connector rewrites the source of what it forwards to its own pod address, so a workstation on the tailnet passes as `10.42.x`. So does every pod in the cluster, Hermes included, which calls the proxy's Service directly.
- **The client address comes from `X-Forwarded-For`, counted from the right.** A LAN client reaches the proxy through `envoy-internal`, which keeps the client's own address (its access log shows `downstream_remote_address` as e.g. `10.10.0.80`) and appends it to the header. `mcp_trusted_proxy_ranges` (the pod network, where Envoy runs) makes LiteLLM trust the header, and `mcp_xff_num_trusted_hops: 1` takes its last entry, the one Envoy wrote: an address a client puts in the header itself is ignored.
- **Without `mcp_trusted_proxy_ranges`, every caller counts as outside**, because `use_x_forwarded_for` is on and LiteLLM won't trust a header from an unknown peer. Remove it and the internal servers disappear for everyone.
- **A server is reachable from anywhere by default.** A new server gets `available_on_public_internet: false` unless it only returns public data, and goes in the table above.

To let another network in, add its range to `mcp_internal_ip_ranges`; a client that reaches the proxy through something other than Envoy also needs that hop's range in `mcp_trusted_proxy_ranges`.

### Using them

Claude Code on a workstation, with the `claude-code` key:

```bash
claude mcp add --scope user --transport http litellm https://litellm.cluster.vwn.io/mcp/ \
  --header "x-litellm-api-key: Bearer $(kubectl -n ai get secret claude-code-litellm -o jsonpath='{.data.api-key}' | base64 -d)"
```

`claude mcp list` should show `litellm` connected, and `/mcp` its tools. A client that only speaks stdio (Claude Desktop) reaches the same URL through `npx mcp-remote <url> --header ...`.

### Adding a server

1. A folder under `litellm/mcp/servers/<name>/` with its `LiteLLMMCPServer`, plus its ExternalSecret, RBAC and egress policy when it needs them, and the folder in `litellm/mcp/kustomization.yaml`.
2. **A hosted server:** its host as a `toFQDNs` entry in `litellm-egress`. **A server the operator runs:** port 3000, which `litellm-egress` already allows, and its own policy like `flux-mcp`'s: in only from the proxy, out only to what it needs. Add it to the [network policies](../network-policies.md) page.
3. Its alias in the `mcpServers` of each team that should get it. Write tools need more than a read-only server: a narrow role and an admission policy that limits which fields it may change.
4. `available_on_public_internet: false`, unless it only returns public data, and a row in the table under [Who may call which servers](#who-may-call-which-servers).

## Hermes

[Hermes](https://github.com/NousResearch/hermes-agent) is an agent that runs all the time: chat from a browser or an app, scheduled jobs, memory, skills and a shell in its own pod. It is the agent for ops work on the cluster, the network and Home Assistant, and calls models and MCP servers only through the proxy's Service, with the `hermes` key (team `hermes`). Its address is in the pod network, so it gets the internal MCP servers ([Who may call which servers](#who-may-call-which-servers)).

| Address                                | Serves                                                              |
| -------------------------------------- | ------------------------------------------------------------------- |
| `https://hermes.${DOMAIN_CLUSTER}`       | The web app (port 9120), and the address Hermes Desktop and the mobile apps connect to |
| `https://hermes-admin.${DOMAIN_CLUSTER}` | The admin dashboard (port 9119)                                     |

Both are on `envoy-internal` only, and both sign in through Pocket ID with Hermes' own OIDC login, not at the gateway.

### Setup

- **Sign-in.** One confidential Pocket ID client, `hermes`, serves both addresses, restricted to the admin group: everyone it admits gets the whole agent, shell included. Callback URLs: `https://hermes.${DOMAIN_CLUSTER}/auth/callback`, `https://hermes.${DOMAIN_CLUSTER}/api/auth/oidc/callback` and `https://hermes-admin.${DOMAIN_CLUSTER}/auth/callback`. Its ID and secret are `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the 1Password item `hermes`, which `hermes-secret` hands to the pod as `HERMES_DASHBOARD_OIDC_CLIENT_ID` and `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`. Create the client and the item before the first deploy: without them the pod never starts.
- **`/etc/hermes/config.yaml`** (`app/resources/config.yaml`) is a read-only overlay that wins over every profile: sign-in, addresses, the terminal, cron reports that replies can continue, and the switched-off fetches. Everything else lives on the `hermes` volume at `/opt/data`, backed up hourly by kopiur.
- **Providers and MCP servers live in each profile**, never in the overlay: declared there, every save in the dashboard strips them from the profile. So the `setup` init container (`app/resources/setup.sh`) runs the image's config migration, which its own boot hook can't as non-root, creates the profiles in `HERMES_PROFILES` (`ops`) that don't exist yet, and points the default profile and those at LiteLLM with `hermes config set`:

    | Setting | When |
    | ------- | ---- |
    | `providers.litellm` (the proxy's `/v1`, `key_env: LITELLM_API_KEY`) and `mcp_servers.litellm` (`/mcp/`, the key as `x-litellm-api-key`, `connect_timeout: 120`, since a cold tool list can pass the default 30 seconds) | Every start: Git wins over the dashboard |
    | `secrets.command` (named profiles only): reads the key from `/mnt/secrets/litellm/api-key` | Every start |
    | `model.provider: custom:litellm`, `model.default: chatgpt/sol`, `model.context_length: 272000` | Only while the profile doesn't use LiteLLM yet, so a model picked in the dashboard survives restarts. Set `model.provider` to anything else and restart to start over |

    `model.context_length` is the LiteLLM model's `maxInputTokens`, which Hermes can't read from the proxy.
- **The `wait-mcp` init container holds the gateway back until every MCP server answers.** Hermes lists its MCP tools once, when it starts, and LiteLLM's tool list leaves out a server it can't reach without failing, so a gateway that starts while one is down runs without that server's tools until its next restart ([KB-001](../../../operations/troubleshooting/kb/001-hermes-missing-mcp-tools.md)). [`wait-mcp.py`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/hermes/app/resources/wait-mcp.py) asks LiteLLM for the tool list with the `hermes` key every 10 seconds until every server in the response's `litellm.ai/server_outcomes` says `ok`. Which servers those are comes from the team's `mcpServers`, so a new server needs no change here. After 5 minutes (`WAIT_MCP_TIMEOUT`) it lets Hermes start anyway and logs the servers still down (`kubectl -n ai logs deploy/hermes -c wait-mcp`): a server outside the cluster that is down shouldn't keep Hermes from starting.
- **The default profile reads the key from the pod's environment** (`LITELLM_API_KEY`); named profiles never do, so they get the same key as a file from `hermes-litellm`. The terminal only gets the variables in `terminal.env_passthrough` (none), but it runs as the same user and can read the file.
- **Add a profile** by adding its name to `HERMES_PROFILES`. Removing a name leaves the profile in place: `hermes profile delete <name>`.
- **A profile's persona, skills and scheduled jobs live in Git**, in [`resources/profiles/<name>/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/hermes/app/resources/profiles), each file listed in the `hermes-profiles` ConfigMap as `<name>.SOUL.md`, `<name>.skill.<skill>.md` or `<name>.cron.yaml`. On each start, `setup.sh` copies the persona and the skills (into the `homelab` skill category, which it also clears of skills that aren't in Git, and locks each one with `hermes curator lock` so the agent can't change it between restarts) and has the profile's open sessions rebuild their system prompt when either changed; [`cron-sync.py`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/hermes/app/resources/cron-sync.py) creates or updates the jobs by name. Git wins: an edit in the dashboard lasts until the next restart. A job removed from the file stays until `hermes -p <name> cron remove <id>`. A profile with jobs has `CRON_DISABLED_TOOLSETS` (code execution, the browser, image and speech generation, vision, computer use, delegation) switched off for its scheduled runs only; its chats keep them.
- **`ops` reports over Signal:** a full check at 07:30 that always reports and says what is new, still open or resolved since the previous morning's report, and an alert watch every two hours from 09:00 to 21:00 that stays silent unless something changed. A run that couldn't read what it needed starts its reply with `[CRON_FAILURE]`, which Hermes records as a failed run and still delivers, so a broken check never passes for a quiet one. A finding from a check the skill no longer has, such as kguardian's vulnerability scan, isn't a failure: the next report lists it once as no longer tracked and drops it. A run that fails outright sends a one-line failure notice instead, without the model, and repeats it every six hours while the job keeps failing. Both run on `chatgpt/` models (Sol and Luna), so they count against the ChatGPT plan's usage limits rather than the `hermes` team's budget. A watch missed while the pod was down is skipped rather than caught up: one fired during startup fails with `Gateway starting: deadline`. The model has to drive Hermes' deferred tools (`tool_search`, then `tool_call` with the exact name) without help: `MiniMax-M3.1-Flash` couldn't, and put resource names into the tool name until Hermes stopped the run.
- **Reply to a report to dig into it.** The reports number their findings, worst first. Replying `investigate 2` on Signal runs the `homelab-investigate` skill on that finding, in a chat on the chat model: what changed in Git and on the cluster before it started, live state against Git, logs from that window, then release notes. It ends with the cause, how sure it is, and a `Fix:` brief to paste into a coding agent. The reply works because `cron.mirror_delivery` in the overlay adds each delivered report to the Signal chat's history; without it Hermes has no record of what it sent. The scheduled runs only triage, so the deep dive costs nothing until you ask for one. The chat resends its whole history to the model on every reply, and Hermes only compacts it near 75% of the window: send `/new` once an investigation is done, so its tool output isn't paid for again on the next reply. A `[SILENT]` watch isn't delivered, so it adds nothing.
- **Scheduled jobs run in local time**, since they are set by a person on the wall clock: `setup.sh` sets every profile's `timezone` to `${CLUSTER_TIMEZONE}` on each start. Hermes reads it from the profile's own `config.yaml`; the `HERMES_TIMEZONE` variable would only reach the default profile, and without either it runs its clock and cron in UTC. The pod has no `TZ`, so its logs stay in UTC.
- **mise installs CLI tools for the shell.** Its binary comes from the `ghcr.io/jdx/mise` image, mounted as an image volume at `/opt/mise`; the tools, shims and global config live on the volume, at fixed `MISE_*` paths so every profile shares one install. Its self-update check is off (`MISE_DISABLE_UPDATE_WARNING`).
- **The probes read the gateway's cron heartbeat** (`/opt/data/cron/ticker_heartbeat`, written every 60 seconds) rather than a port, so a stalled scheduler restarts the pod.

### Its egress

`hermes-egress` allows only:

| Destination | Port | Why |
| ----------- | ---- | --- |
| CoreDNS | 53 | Name lookups, through Cilium's DNS proxy for the names below |
| The LiteLLM proxy | 4000 | Models and MCP servers |
| `signal-cli` | 8080 | [Signal](#signal) messages, through the daemon's JSON-RPC API and event stream |
| `envoy-external` pods | 10443 | Pocket ID: discovery, tokens and keys for the sign-in |
| `models.dev` | 443 | Model metadata, fetched at start and in the background, with no off switch |
| `hermes-agent.nousresearch.com`, `nousresearch.github.io` | 443 | Hermes' published plugin catalog and skill hub index, read-only JSON. The catalog's address redirects to GitHub Pages, so it only loads with both. It also lists the plugins Nous has withdrawn, which Hermes then refuses; several code paths fetch it whatever the lazy-install switches say |
| `github.com`, `api.github.com`, `*.githubusercontent.com`, `mise-versions.jdx.dev`, `tuf-repo-cdn.sigstore.dev` | 443 | mise: release downloads, version lists, and Sigstore's trust root to verify GitHub's attestations (without it an install hangs) |

The names on 443 are checked twice: `toFQDNs` opens the addresses they resolve to, and `serverNames` lets a connection to those addresses through only when its TLS handshake asks for one of the same names. The second check matters because Cloudflare and GitHub Pages serve many unrelated sites from one address: without it, any site that shares an address with `models.dev` or the catalogs would be reachable. The two lists must match; a name only in `toFQDNs` is refused at the TLS handshake.

So tools from GitHub releases and the aqua registry install, and nothing from other hosts. Skill hub installs, `pip` and direct web fetches fail; web search goes through `kagi`. Hermes has no GitHub token; one an injection brings could push data to GitHub, which was accepted for mise. mise calls GitHub's API without a token, which allows 60 requests an hour.

Fetches Hermes makes on its own are off, or each would fire `CiliumEgressPolicyDenied`: the model catalog (`model_catalog.enabled: false`), the model lists of OpenRouter and the Nous Portal, which the model picker downloads to see which models can reason (`model_catalog.excluded_providers`, which also hides them from the picker; the picker's other providers make no request, so they stay listed), the update check (`updates.check: false`), telemetry, and boto3's probe of the EC2 metadata address (`AWS_EC2_METADATA_DISABLED`). Lazy installs of tool dependencies and default plugins are off too (`HERMES_DISABLE_LAZY_INSTALLS` on both containers, `security.allow_lazy_installs: false` in the overlay), so Hermes reads its catalogs but installs nothing from them. Only installing a skill from the hub, or a plugin from the dashboard, still tries hosts outside the list; a drop from those is expected.

Two of Hermes' built-in toolsets are off for every profile and platform (`agent.disabled_toolsets` in the overlay, which Hermes applies last, tool by tool):

- **`web`** (`web_search`, `web_extract`). With no backend configured they fall back to the anonymous free tiers of Exa, Parallel, Firecrawl and Keenable, which `hermes-egress` drops: each call would wait 30 to 60 seconds for a timeout and fire `CiliumEgressPolicyDenied`. With the toolset off the model only sees `kagi`. `web.keyless_fallback` stays at its default: nothing calls it.
- **`connections`**, Nous' hosted connectors (a Nous Portal feature we don't use). On, it logs `Connector search failed (D32)` whenever the model searches for one.

### Signal

The `ops` profile chats over Signal, with a number of its own, through the [signal-cli](https://github.com/AsamK/signal-cli) daemon in the `signal-cli` app. Hermes doesn't talk to Signal itself: it reads messages from the daemon's event stream and sends through its JSON-RPC API (`http://signal-cli.ai.svc.cluster.local:8080`). Only the daemon reaches Signal's servers, so the Hermes pod keeps no internet access for it.

- **Only you may message it**, by number and by Signal account UUID (`SIGNAL_ALLOWED_USERS`). Hermes checks one identifier per message: the number when Signal includes it, which it only does once you've shared it with Hermes' number, and the UUID otherwise. The UUID isn't shown in the Signal apps; a dropped message logs it (`Dropped a message from unrecognized signal user …` in `profiles/ops/logs/gateway.log`).
- **Scheduled jobs report to you** with `--deliver signal`: `SIGNAL_HOME_CHANNEL` is your UUID, which works whatever your number's privacy settings are.
- **The settings go into the `ops` profile's `.env`**, written by `setup.sh` (`HERMES_SIGNAL_PROFILE`), not the pod's environment, where the default profile would pick Signal up too. One number belongs to one profile. They come from the `hermes-signal` Secret, built from three fields of the `hermes` 1Password item: `SIGNAL_ACCOUNT_NUMBER` (Hermes' number, `+31…`), `SIGNAL_OWNER_NUMBER` and `SIGNAL_OWNER_UUID` (yours). Until the number is there, `setup.sh` skips Signal. Removing the fields later leaves the settings in the profile's `.env`; delete them there.
- **The daemon runs in multi-account mode** (`daemon --http`, no `--account`): it starts before a number is registered, registration goes through its API, and Hermes names the account in every call. One pod only (`Recreate`, the chart's default here): two daemons would fight over the same keys.
- **Its API has no authentication** and can send, read and register as the account, so the `signal-cli` policy admits only the Hermes pod and the kubelet's probes, and lets the daemon reach only `**.signal.org` (`**`, since the chat connection is `grpc.chat.signal.org`, two labels below `signal.org`).
- **That API is also a way out.** The shell in the Hermes pod can make the daemon send a message to any number as Hermes, so an injected instruction could send what Hermes read to a stranger's phone. Accepted with the rest of Hermes' risks.
- **Its volume holds the account's keys**, backed up by kopiur. Losing it means registering the number again, and your contacts see a safety-number change.
- **Hermes has its own number.** Linking it as a device to your personal account would hand it every conversation on that account. Keep the number: a lapsed number can be registered by someone else.

**Registering the number**, from the Hermes pod (the only one the policy lets in), once both apps run:

1. Solve the captcha at [signalcaptchas.org/registration/generate.html](https://signalcaptchas.org/registration/generate.html) and copy the `signalcaptcha://…` link it opens.
2. Request the code by SMS (`"voice": false`). A number that can't receive SMS: wait a minute, then request again with `"voice": true`.
3. Verify the code, set a profile name, and set a PIN (registration lock), so nobody can take the number over by registering it again.

```sh
kubectl -n ai exec -it deploy/hermes -c app -- sh
rpc() { curl -s http://signal-cli.ai.svc.cluster.local:8080/api/v1/rpc \
  -H 'content-type: application/json' -d "$1"; echo; }
rpc '{"jsonrpc":"2.0","id":1,"method":"register","params":{"account":"+31…","captcha":"signalcaptcha://…","voice":false}}'
rpc '{"jsonrpc":"2.0","id":2,"method":"verify","params":{"account":"+31…","verificationCode":"123456"}}'
rpc '{"jsonrpc":"2.0","id":3,"method":"updateProfile","params":{"account":"+31…","givenName":"Hermes"}}'
rpc '{"jsonrpc":"2.0","id":4,"method":"setPin","params":{"account":"+31…","pin":"…"}}'
```

Then add the three fields to the `hermes` item. Reloader restarts Hermes when `hermes-signal` changes, and `setup.sh` switches Signal on for `ops`.

### Gotchas

- **The image has older date tags** (`v2026.9.24`) that sort above the `v0.x` releases, so Renovate is kept on `v0.x`, and holds each release for three days.
- **An upgrade migrates its databases.** Rolling back the image doesn't undo that; restore the kopiur snapshot of the `hermes` volume (`just k8s kopiur snapshots ai`) instead, and check the last one is recent before merging an update.
- **It runs as UID and GID 10000, never as root.** That is the image's own `hermes` user, with `/opt/data` as its home: the only UID in its `/etc/passwd`, so any other leaves the shell without a user name or home. The image itself starts as root, so its startup hook can remap the user (`HERMES_UID`) and chown the volume before s6 drops each service to `hermes`. Started as 10000, that hook can't, so `HERMES_UID` does nothing and the `setup` init container runs the config migration instead. The kopiur mover uses the same UID and GID (`KOPIUR_MOVER_UID`, `KOPIUR_MOVER_GID`), so restored files keep their owner.
- **s6 needs `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES`** to start on the `/run` emptyDir.
- **`setup.sh` writes `${LITELLM_API_KEY}` into the profiles literally**, for Hermes to expand, so its ConfigMap (`hermes-scripts`) has Flux's substitution off. The overlay's ConfigMap keeps it, for `${DOMAIN_ID}` and `${DOMAIN_CLUSTER}`.
- **`hermes mcp test litellm`** lists the tools Hermes gets through the proxy (in the pod, with `HOME` set to `/opt/data`; add `-p ops` for the named profile).

## Admin UI login

The Admin UI signs in through Pocket ID, with the OIDC client `LiteLLM` (callback `https://litellm.${DOMAIN_CLUSTER}/sso/callback`, PKCE on). The `GENERIC_*` variables on the `LiteLLMProxy` configure it, with endpoints from `https://${DOMAIN_ID}/.well-known/openid-configuration`.

- **The login page goes straight to Pocket ID** (`auto_redirect_ui_login_to_sso`), and **no username or password works for `/login`**: not the master key, not a database user. `disable_password_login_when_sso_enabled` blocks every password, but LiteLLM applies it only while the SSO settings are complete. `disable_env_credential_login` blocks the master key and `UI_USERNAME`/`UI_PASSWORD` unconditionally, so a missing client ID or secret doesn't bring the master-key login back.
- **The role comes from the custom claim `litellm_role`** (`GENERIC_USER_ROLE_ATTRIBUTE`), set on the user or group in Pocket ID: `proxy_admin` for full access. It is read on every sign-in and overrides the role in the database, so change it in Pocket ID, not in the Admin UI. Without the claim a user keeps their stored role, and a new one gets `internal_user_viewer`.
- **Without a licence, LiteLLM refuses a new SSO user once its user table counts 5.**
- **The master key still authenticates the API** (`Authorization: Bearer <master key>`): the operator and `LiteLLMVirtualKey`s are unaffected.
- **If Pocket ID is down,** the UI is unreachable but the API isn't. To get the UI back, remove `auto_redirect_ui_login_to_sso`, `disable_env_credential_login` and `disable_password_login_when_sso_enabled` from the `LiteLLMProxy` and log in as `admin` with the master key.

## Metrics

The `prometheus` callback (`litellmSettings.callbacks`) exposes request, token, spend, latency and deployment-health metrics on `/metrics/`, and the `litellm` `ServiceMonitor` scrapes them.

- **`/metrics` needs an admin key.** An ordinary virtual key gets a 401. Prometheus scrapes with the `litellm-prometheus` `LiteLLMVirtualKey`, which belongs to the LiteLLM user `prometheus` with the role `proxy_admin_viewer`: it can read everything an admin can, but gets a 403 on every model call and every write. Not the master key: the Prometheus Operator copies a scrape credential into Prometheus's config, and Prometheus has no egress policy.
- **The `prometheus` user is only in the database.** The operator has no CRD for users, so it was created once through the API. After a fresh database (a `components.postgres/cnpg=init` bootstrap, not a restore), create it again before the key:

    ```bash
    curl -s -X POST -H "Authorization: Bearer <master key>" -H "Content-Type: application/json" \
      https://litellm.cluster.vwn.io/user/new \
      -d '{"user_id": "prometheus", "user_role": "proxy_admin_viewer", "auto_create_key": false}'
    ```

    If the key was created first, the user gets an ordinary role and the scrape fails with a 401: set the role with `/user/update` instead (same body without `auto_create_key`).

- **When the key and the ServiceMonitor are created together** (a fresh bootstrap, a recreated key), the Prometheus Operator can see the ServiceMonitor before the `litellm-prometheus` Secret exists. It rejects it (an `InvalidConfiguration` event on the ServiceMonitor) and doesn't look again when the Secret appears, only at its next sync. To force one: `kubectl -n observability rollout restart deploy/kube-prometheus-stack-operator`.

### Alerts

`litellm-rules` (`app/prometheusrule.yaml`) alerts through Alertmanager, as the rest of the cluster does. LiteLLM's own e-mail alerts are off: it mails only a user's own address, and the operator's keys belong to users without one, so they would send next to nothing.

- **`LiteLLMModelFailing`**: at least 3 failed calls to one model in 30 minutes, and none succeeded. Errors the caller causes (`400`, `404`, `422`) don't count; an expired or out-of-credit provider key (`401`, `403`, `429`) and an outage do.
- **`LiteLLMTeamBudgetLow`** and **`LiteLLMKeyBudgetLow`**: less than 20% of a team's or key's `maxBudget` left, for 15 minutes.

LiteLLM sets the budget gauges when a request from that team or key comes in, so a team appears only once it has spent something, and after a restart only once it is used again. The gauge also keeps its last value until the next request: an alert can stay firing after the budget period has reset, until the team or key is used again.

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
- **A team that gets both outside text and a server that acts can be steered by that text.** See [Prompt injection](#prompt-injection) before adding a server to a team, or a destination to `hermes-egress`.
- **Back up Hermes before merging its update.** Renovate holds its releases for three days. An upgrade migrates its databases, which rolling back the image doesn't undo: restore the kopiur snapshot of the `hermes` volume instead.

## Operating

```bash
kubectl -n ai get litellmproxy,litellmmodel            # Ready, and the model count
kubectl -n ai get litellmmcpserver,litellmteam,litellmvirtualkey
kubectl -n ai logs deploy/litellm
curl -s -H "Authorization: Bearer $KEY" https://litellm.cluster.vwn.io/v1/models
```

- **Admin UI:** `https://litellm.${DOMAIN_CLUSTER}/ui`, through Pocket ID ([Admin UI login](#admin-ui-login)).
- **After changing `litellm-secret`**, delete the pod once the ExternalSecret has refreshed: the operator doesn't roll the Deployment on Secret changes. `kubectl -n ai delete pod -l app.kubernetes.io/name=litellm`.
- **Add a model:** a `LiteLLMModel` in its own file in `app/models/<provider>/`, listed in that folder's `kustomization.yaml`. A new provider is a new folder, listed in `app/models/kustomization.yaml`. A new host needs a rule in `litellm-egress` first, and a new provider's key a field in the `litellm` item.
- **Check the ChatGPT login** with one request through the proxy. A reply means it works; a `401` with `token_expired`, or `There are no healthy deployments`, means it doesn't:

    ```bash
    kubectl -n ai exec deploy/litellm -- python -c '
    import json, os, urllib.error, urllib.request
    body = {"model": "chatgpt/luna", "messages": [{"role": "user", "content": "Reply with OK"}]}
    req = urllib.request.Request("http://localhost:4000/v1/chat/completions", json.dumps(body).encode(),
        {"Authorization": "Bearer " + os.environ["LITELLM_MASTER_KEY"], "Content-Type": "application/json"})
    try: print(json.load(urllib.request.urlopen(req, timeout=90))["choices"][0]["message"]["content"])
    except urllib.error.HTTPError as e: print(e.code, e.read().decode()[:300])'
    ```

    The image has no `curl`. Past failures are in the logs: `kubectl -n ai logs deploy/litellm --since=24h | grep -iE "ChatgptException|re-login required"`.

- **Log in to ChatGPT** the first time, again when the logs say `ChatGPT refresh token failed, re-login required`, and when requests fail with `401` and `token_expired`. The last happens when OpenAI rejects a token before its `expires_at` in `auth.json`, as after the subscription lapses and is renewed: the proxy only refreshes once that time has passed, so until then it keeps sending the rejected token. Until the login, `chatgpt/` requests fail. The device login only starts when `auth.json` has neither a token that is still valid by its `expires_at` nor a refresh token that works: otherwise the command below uses those and prints nothing. So move the file aside first:

    ```bash
    kubectl -n ai exec deploy/litellm -- mv /app/tokens/chatgpt/auth.json /app/tokens/chatgpt/auth.json.old
    kubectl -n ai exec -it deploy/litellm -- python -c \
      "from litellm.llms.chatgpt.authenticator import Authenticator; Authenticator().get_access_token()"
    ```

    It prints a URL and a code: open the URL, sign in to the ChatGPT account and enter the code. The proxy reads the file on the next request. Then delete `auth.json.old`.
