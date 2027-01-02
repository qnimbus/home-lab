---
description: How the LiteLLM gateway wires models, MCP servers, keys and clients together
---

# AI

Everything AI goes through one gateway, [LiteLLM](https://github.com/BerriAI/litellm) in the `ai` namespace, which forwards model calls to the llama.cpp servers on the NAS and to hosted providers, and MCP calls to a set of MCP servers. The cluster runs no models of its own. Apps and workstations hold a scoped LiteLLM key, never a provider key. Per-app details and gotchas are in [App Notes](app-notes.md#ai).

Manifests: [`kubernetes/apps/ai`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai).

## Overview

```mermaid
graph LR
    cc(Claude Code<br/>on a workstation) -->|litellm.cluster.vwn.io/mcp/| int[envoy-internal]
    int --> proxy[LiteLLM proxy]
    phone(Browser / Hermes apps) -->|hermes.cluster.vwn.io| int2[envoy-internal]
    int2 --> hermes[Hermes]
    hermes -->|litellm.ai.svc:4000<br/>/v1 and /mcp/| proxy
    apps(Paperless, paperless-gpt,<br/>kguardian) -->|litellm.ai.svc:4000/v1| proxy
    proxy --> nas[(llama.cpp on the NAS)]
    proxy --> models[(Anthropic, OpenAI, ChatGPT,<br/>Gemini, MiniMax, TypeSafe)]
    proxy --> mcp[MCP servers]
    proxy --- pg[(Postgres)]
    proxy --- df[(Dragonfly)]
    op[litellm-operator] -.->|reconciles CRs| proxy
```

- **Apps in the cluster** call the proxy's Service directly (`http://litellm.ai.svc.cluster.local:4000/v1`, OpenAI-compatible).
- **Workstations** reach it at `https://litellm.${DOMAIN_CLUSTER}`, which only has a route on `envoy-internal`. They use it for MCP only.
- **[Music Assistant](#music-assistant)**, on the Home Assistant server, calls models through the same route.
- **Admin UI** logins go through Pocket ID; the API and `/mcp/` take keys (see [App Notes](app-notes.md#litellm)).

Everything is declared as custom resources of home-operations' [litellm-operator](https://github.com/home-operations/litellm-operator), which runs from its own folder, [`kubernetes/apps/ai/litellm-operator`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm-operator) (Flux Kustomization `litellm-operator`: the operator HelmRelease and its CRDs, on the chart's defaults). Apps that declare their own LiteLLM keys depend on it. The proxy is split over two Flux Kustomizations in [`kubernetes/apps/ai/litellm`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm):

| Kustomization | Path | Contents |
| --- | --- | --- |
| `litellm` | `app/` | `LiteLLMProxy`, models, egress policy, route, alert rules, ServiceMonitor and its key, Postgres ([postgres](components.md)), cache ([dragonfly](components.md)) and the ChatGPT token volume ([kopiur](components.md)) |
| `litellm-mcp` | `mcp/` | MCP servers, the `claude-code` and `hermes` teams, and the key of the first |

Both depend on `litellm-operator` for the CRDs, and `litellm` on `rook-ceph-cluster` for its volume. `litellm` health-checks the proxy, its Postgres and its Dragonfly, so a Dragonfly that never turns Ready fails the Kustomization.

The operator turns the `LiteLLMProxy` and every `LiteLLMModel` in the namespace into a ConfigMap (`config.yaml`), a Deployment and a Service, all named `litellm`. A config change rolls the pod through a hash annotation.

Postgres holds keys, users, teams and spend; Dragonfly (`litellm-dragonfly`) is the response cache and the router's state. `cache: true` answers a request identical to an earlier one (same model, messages and parameters) from the cache, without calling the model or counting spend; a client skips it per request with `cache: {"no-cache": true}`. The router keeps its rate-limit, cooldown and usage counters there too, so they outlive a proxy restart. Models are file-backed (`store_model_in_db: false`): Git is the only source, and a model added in the Admin UI is gone after the next reconcile.

## Models

One folder per provider in [`app/models`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/app/models) (`anthropic`, `chatgpt`, `gemini`, `minimax`, `nas`, `openai`, `typesafe`), one `LiteLLMModel` per file, each named `<provider>/<model>` in LiteLLM (the name clients and keys use). Provider API keys come from the `litellm` 1Password item through `litellm-secret`, and a model names its key with `params.apiKeyRef`; the ChatGPT models sign in with a login instead (see [ChatGPT subscription](#chatgpt-subscription)).

A failed model call is retried 3 times, and a provider that sends nothing for 10 minutes fails it (`routerSettings`: `num_retries: 3`, `timeout: 600`). LiteLLM's defaults are 2 retries and 6000 seconds, which let a hung provider hold a request for 100 minutes. The timeout is a wait for data, not a total: a streamed answer runs as long as chunks keep coming, but a non-streamed one must arrive whole within 10 minutes.

### NAS

Through the NAS's Traefik with the `openai/` provider. The chat server keeps one model loaded (`--models-max 1`) and unloads it after 30 idle minutes, so a request for another model, or the first one after a pause, waits for it to load.

| Model | Server | Notes |
| --- | --- | --- |
| `nas/Qwen3.6-35B-A3B` | `llama.${DOMAIN_APP}` | Vision; reasoning off |
| `nas/Qwen3.6-35B-A3B-Thinking` | `llama.${DOMAIN_APP}` | The same preset, reasoning on |
| `nas/Qwen3.8-27B` | `llama.${DOMAIN_APP}` | |
| `nas/GLM-OCR` | `llama.${DOMAIN_APP}` | OCR; 16K context |
| `nas/harrier-oss-v1-0.6b` | `embeddings.${DOMAIN_APP}` | Embeddings |

- **The chat models answer Responses API requests through LiteLLM** (`use_chat_completions_api: true` in `params.additional`). LiteLLM turns each request into a chat completion instead of passing it on: llama.cpp's own Responses API rejects `previous_response_id`, which the Admin UI's chat sends from the second message on.
- **`nas/Qwen3.6-35B-A3B-Thinking` is the `Qwen3.6-35B-A3B` preset with thinking turned on per request**, so switching between the two loads nothing. `params.additional` adds `chat_template_kwargs: {enable_thinking: true}`, `temperature: 1.0` and `top_p: 0.95` to every request, Qwen's values for thinking.
- **A follow-up in the Admin UI's chat starts without the earlier turns.** LiteLLM rebuilds them from its spend logs, and those hold no prompts or answers (`store_prompts_in_spend_logs` is off), so the model gets only the new message. Start a new chat per question, or use a client that sends the whole conversation.

`maxInputTokens` is each preset's `ctx-size` in `docker/nas/10-llama/config/`, and so is `maxOutputTokens` for a chat model, unless the preset caps replies with `n-predict` (`GLM-OCR`). Change them together. Left out, LiteLLM takes the output limit from the server's `/v1/models`, whose `context_length` is the model's training context (262,144 for the Qwen models), not the `ctx-size` it was loaded with.

### Hosted

| Model | Billed to | Notes |
| --- | --- | --- |
| `anthropic/claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5` | Anthropic API, per token | |
| `openai/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`, `gpt-6.2-astra`, `gpt-6.2-sol`, `gpt-6.3-astra` | OpenAI API, per token | `temperature` dropped: the GPT-6 models reject it |
| `openai/text-embedding-3-small` | OpenAI API, per token | Embeddings |
| `minimax/MiniMax-M4`, `MiniMax-M3`, `MiniMax-M3.1-Flash` | MiniMax API, per token | `reasoning_split`; cache points on the system prompt and last message |
| `gemini/gemini-4-carbon`, `gemini-4-neon` | Gemini API, per token | Prompts aren't used to train Google's models: see [Gemini](#gemini) |
| `chatgpt/gpt-6-astra`, `gpt-6-luna`, `gpt-6.1-sol`, `gpt-6.2-astra`, `gpt-6.2-sol`, `gpt-6.3-astra` | ChatGPT subscription | Logged as $0; counts against the plan's usage limits |
| `chatgpt/gpt-image-2` | ChatGPT subscription | Images (`/v1/images/generations`); the same limits |

- **A hosted model's `info` holds only what LiteLLM's bundled model map gets wrong or lacks.** The map (`litellm/model_prices_and_context_window_backup.json` in the image) fills in every field left out, prices included, and the Admin UI's spend comes from it. Check a value at the provider before adding it, and check the map before adding a price. A model the map doesn't know at all needs its `info` and prices set by hand, as the NAS models do.
    - **`maxInputTokens` caps a model below the provider's long-context price tier.** `anthropic/claude-haiku-5-5` stops at 100,000 tokens, where Anthropic's price goes up 5×. `openai/gpt-6*` stop at 272,000, where OpenAI starts billing the whole prompt at double the input rate (its limit is 922,000). `minimax/MiniMax-M3` stops at 512,000, where MiniMax doubles its prices. A longer request fails with `ContextWindowExceededError` and never reaches the provider. To allow a longer context for one model, raise its `maxInputTokens` to the provider's limit; the map already has the higher tier's prices. Sonnet, Opus, `MiniMax-M4`, `MiniMax-M3.1-Flash`, the Gemini models and `chatgpt/` have no such tier, so they have no cap.
- **The router refuses a request longer than the model's `maxInputTokens`** (`enable_pre_call_checks`). Before sending, it counts the messages, the Responses API's input and instructions, the tool definitions and Anthropic's `system` block. Without the setting, `maxInputTokens` is only a label and LiteLLM sends the request anyway.
    - **The count is an estimate.** LiteLLM uses its own tokenizer for each model family, not the provider's, so a request just under a cap can still land just over the provider's threshold.
    - **For the NAS models it catches only a prompt over `ctx-size`.** `ctx-size` holds the prompt and the reply together, so a prompt close to it still gets a reply cut short by llama.cpp.
- **A GPT-6 chat request goes through the Responses API when it needs to.** LiteLLM decides per request: a request with tools and reasoning on, a reasoning summary or tool search goes through `/v1/responses`, and anything else through Chat Completions. OpenAI's Luna and Sol only call tools while reasoning through the Responses API. `mode: responses` in `info` would send every request that way; it isn't set. `chatgpt/` always uses the Responses API.
- **Models LiteLLM's map doesn't know yet carry their own `info` and prices:** `MiniMax-M4`, from MiniMax's model and pricing pages, and `gpt-6.3-astra` (both `openai/` and `chatgpt/`), from its entry on the `main` branch of LiteLLM's map, ahead of a release. Remove them once a LiteLLM release lists the model. `gemini-4-carbon` is in the map, but with the wrong prices ($2/$10 per 1M instead of Google's $4/$20) and the long-decode output limit (1,048,576) instead of the usual 65,536, so it sets those. `gemini-4-neon` has the same output limit in the map, so it sets `maxOutputTokens` too.

### ChatGPT subscription

`openai/` and `chatgpt/` reach the same models through different doors. `openai/` is OpenAI's API, paid per token with an API key. `chatgpt/` is the ChatGPT subscription, through the Codex backend at `chatgpt.com` that OpenAI's Codex CLI uses: a flat monthly fee with rolling and weekly limits instead of a bill. The prefix decides which one pays. The provider calls `chatgpt.com` (the Codex backend) and `auth.openai.com` (the device login and token refreshes), which `litellm-egress` allows. The Codex backend adds its own system prompt, ignores `response_format` and output-token limits, and has no embeddings, so an app that needs structured output, embeddings or predictable limits uses `openai/`.

The login is a file, not a secret. The proxy keeps it in `/app/tokens/chatgpt/auth.json` (`CHATGPT_TOKEN_DIR`), on the `litellm` volume, and rewrites it on every token refresh. The refresh token works only once, so a copy in 1Password would be stale after the first refresh: the volume and its hourly backup are the only copies. The login itself runs in the proxy's pod; [App Notes](app-notes.md#litellm) has the commands. Without a valid file, requests to the `chatgpt/` models fail with `There are no healthy deployments for this model`.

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

| Alias | Points at |
| --- | --- |
| `anthropic/opus`, `anthropic/sonnet`, `anthropic/haiku` | `claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5` |
| `openai/astra`, `openai/luna`, `openai/sol` | `gpt-6.3-astra`, `gpt-6-luna`, `gpt-6.2-sol` |
| `chatgpt/astra`, `chatgpt/luna`, `chatgpt/sol` | the same, through the ChatGPT subscription |
| `gemini/carbon`, `gemini/neon` | `gemini-4-carbon`, `gemini-4-neon` |
| `minimax/minimax`, `minimax/minimax-flash` | `MiniMax-M4`, `MiniMax-M3.1-Flash` |
| `typesafe/jev` | `jev-1.14.0` |

- **A version-less provider ID isn't an alias for the newest model.** OpenAI's `gpt-6-astra` is GPT-6 Astra itself (it tracks that model's snapshots), not 6.3.
- **A key lists the alias, not the model.** A key or team whose `models` names only `openai/astra` may call the alias but not `openai/gpt-6.3-astra` or any other version. A client that has to stay on one model, for its budget or its behaviour, lists that model instead: `hermes` names `MiniMax-M3`, which costs less than `MiniMax-M4`.
- **Renovate opens a pull request when a newer model of a family appears** in [LiteLLM's model map](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json) (the `custom.litellm-models` datasource in `.renovaterc.json5`). Each alias carries a `# renovate:` comment with a versioning regex that matches only its family and provider. The pull request only moves the alias. Before merging it, add the new model's `LiteLLMModel` with its limits and prices, and compare its price with the old one: newer isn't always cheaper (`MiniMax-M4` costs more than `MiniMax-M3`). Until the model exists, every request to the alias fails.
    - **The map Renovate reads is on LiteLLM's `main`, ahead of the release we run.** Check whether the image's map has the model too. If it doesn't, the `LiteLLMModel` carries its own `info` and prices until a release has it, as `gpt-6.3-astra` does.
    - **Move the `openai/` and `chatgpt/` aliases of a family together.** Renovate opens a pull request for each, and merging only one leaves the two on different models.
- **A model the map doesn't list yet gets no pull request.** MiniMax-M4 isn't in it, so `minimax/minimax` was moved by hand.

## Keys and teams

Nobody gets the master key: the operator uses it (`apiAccess`) to manage keys through the proxy's admin API. Every client has its own `LiteLLMVirtualKey`, which the operator creates through that API and writes to a Secret (`api-key`) next to the CR. The key's `models` list is what the client may call; a key that needs no model gets `no-default-models`, which matches none.

| Key | Lives in | Models | MCP |
| --- | --- | --- | --- |
| `claude-code` | `ai/litellm/mcp` (team `claude-code`); copied to 1Password | none | the `claude-code` team's servers |
| `hermes` | `ai/hermes` (team `hermes`) | `chatgpt/luna`, `chatgpt/sol`, `minimax/MiniMax-M3`, `minimax/MiniMax-M3.1-Flash` | the `hermes` team's servers |
| `kguardian` | `observability/kguardian` | `minimax/MiniMax-M3`; $5 per 30 days | — |
| `paperless` | `default/paperless` | `nas/Qwen3.6-35B-A3B`, `nas/harrier-oss-v1-0.6b` | — |
| `paperless-gpt` | `default/paperless-gpt` | `nas/Qwen3.6-35B-A3B`, `nas/GLM-OCR` | — |
| `music-assistant` | `ai/litellm` | `chatgpt/luna`, `chatgpt/gpt-image-2` | — |
| `litellm-prometheus` | `ai/litellm` (user `prometheus`) | none | —; it scrapes `/metrics` (see [Monitoring](#monitoring)) |

- **Consumer keys** are declared in the consuming app's own `app/` folder, with `proxyNamespace: ai`, `proxyRef: litellm` and only the models it needs. The app reads the Secret and points at `http://litellm.ai.svc.cluster.local:4000/v1`.
- **Consumer apps depend on `litellm-operator`, not `litellm`, on purpose:** they only need the CRD, and depending on the proxy would hold back every reconcile of the app while LiteLLM, its Postgres or Dragonfly is unhealthy. On a fresh install the key waits for the proxy and Flux retries.
- **MCP access is granted per team:** a key gets no MCP servers unless its team lists them, and the operator has no per-tool allowlist. The `hermes` team's own `models` list also has the `minimax/minimax` and `minimax/minimax-flash` aliases, but its key's list leaves them out, so Hermes can't call them. The team has a budget of $10 per 30 days.

| Team | Servers | Models |
| --- | --- | --- |
| `claude-code` | `alertmanager`, `context7`, `flux`, `home_assistant`, `homepage`, `kguardian`, `kubectl`, `kubesearch`, `unifi_network` | none (`no-default-models`) |
| `hermes` | `alertmanager`, `context7`, `flux_operate`, `home_assistant_read`, `homepage`, `kagi`, `kguardian`, `kubectl`, `kubesearch`, `unifi_network` | `chatgpt/luna`, `chatgpt/sol`, `minimax/minimax`, `minimax/MiniMax-M3`, `minimax/minimax-flash`, `minimax/MiniMax-M3.1-Flash`; $10 per 30 days |

`claude-code` gets no `kagi`, which is paid per search while Claude Code has a web search of its own, and no `flux_operate`. `hermes` gets `flux_operate` instead of `flux`: the same reading, so one would only duplicate the other's tools. It gets `home_assistant_read` instead of `home_assistant`: it reads the house, and a change there is the owner's (see [Prompt injection](#prompt-injection)). Its `chatgpt/` aliases are meant as Hermes' default and MiniMax as its fallback, set in Hermes' own model configuration (the team only lists what it may call): the subscription is logged as $0, so it leaves the budget to MiniMax, but it shares the plan's usage limits with everyone else on it.

### Music Assistant

Music Assistant runs on the Home Assistant server, not in the cluster, so its key is declared with the proxy. Its AI features use the "OpenAI Compatible" plugin, set up in Music Assistant's web interface:

- **Address:** `https://litellm.${DOMAIN_CLUSTER}/v1`.
- **Key:** `api-key` from the `music-assistant-litellm` Secret in `ai`, pasted in by hand, so a new key needs a manual update there.
- **Models:** `chatgpt/luna` for text and `chatgpt/gpt-image-2` for playlist covers.

Both are billed to the [ChatGPT subscription](#chatgpt-subscription) and share its limits with Hermes. Its prompts hold listening habits, which go to that ChatGPT account.

## MCP servers

The proxy serves every MCP server at one endpoint, `https://litellm.${DOMAIN_CLUSTER}/mcp/`, so a client needs one URL and one key. Tools appear as `<server>-<tool>`. The servers and teams are in [`litellm/mcp`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/mcp), one folder each.

| Server | Runs | Reaches | Access |
| --- | --- | --- | --- |
| `flux` | [flux-operator-mcp](https://fluxoperator.dev/docs/mcp/) `--read-only`, pod `flux-mcp` | the Kubernetes API | Service account `flux-mcp`: `view` plus `flux-mcp-read`. No Secrets, no exec, no writes |
| `flux_operate` | the same image without `--read-only`, pod `flux-operate-mcp` | the Kubernetes API | Service account `flux-operate-mcp`: the same reading, plus the few fixes in [Fixing the cluster through an agent](#fixing-the-cluster-through-an-agent) |
| `kubectl` | [kubectl-mcp-server](https://github.com/rohitg00/kubectl-mcp-server) `--read-only`, pod `kubectl-mcp` | the Kubernetes API | Service account `kubectl-mcp`: `view` plus `flux-mcp-read`, as `flux`. `--read-only` hides every write tool, and the role couldn't do them anyway |
| `alertmanager` | [alertmanager-mcp-server](https://github.com/ntk148v/alertmanager-mcp-server), pod `alertmanager-mcp` | Alertmanager, in `observability` | Read-only: alerts, alert groups, silences and receivers. `allowed_tools` hides its silence and alert writes, and its policy lets only `GET` reach Alertmanager, which has no login of its own |
| `home_assistant` | [ha-mcp](https://github.com/homeassistant-ai/ha-mcp), pod `home-assistant-mcp` | Home Assistant, `${HOME_ASSISTANT_LAN_HOST}:8123` | Full control: whatever the Home Assistant user behind its token may do, devices and configuration included |
| `home_assistant_read` | the same image with `READ_ONLY_MODE=true`, pod `home-assistant-read-mcp` | Home Assistant, `${HOME_ASSISTANT_LAN_HOST}:8123` | Read-only, with the same token: ha-mcp hides every tool that could write and blocks the write actions of the mixed ones when called. The token could still write, so the server is the limit, not Home Assistant |
| `kubesearch` | [kubesearch-mcp](https://github.com/perfectra1n/kubesearch-mcp), pod `kubesearch-mcp` | GitHub | Public data only: kubesearch.dev's databases and clones of public repositories |
| `unifi_network` | [unifi-network-mcp](https://github.com/sirkirby/unifi-network-mcp), pod `unifi-network-mcp` | the gateway, `10.10.0.1:443` | Read-only twice over: the server runs with `UNIFI_NETWORK_READ_ONLY=true`, and its local account on the gateway is view-only |
| `kguardian` | kguardian's llm-bridge, in [observability](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md) | kguardian's broker | Read-only: the pod traffic and syscalls kguardian has observed, and the network policies and seccomp profiles it generates from them. Nothing is applied |
| `homepage` | [Homepage](https://gethomepage.dev/configs/mcp/)'s own `/api/mcp`, in [default](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/README.md) | its own config files | Read-only: the dashboard's configuration, with `{{HOMEPAGE_VAR_*}}` placeholders instead of their values. Writes are off in Homepage, its config is a ConfigMap mount, and `allowed_tools` hides the write tools |
| `context7` | hosted, `mcp.context7.com` | | `CONTEXT7_API_KEY` from the `litellm` item |
| `kagi` | hosted, `mcp.kagi.com` | | `KAGI_API_KEY` from the `litellm` item. Kagi's Search API is billed per call, apart from a Kagi subscription |

Operator-run servers are `LiteLLMMCPServer` resources with a `workload`, which the operator runs as a Deployment and a Service named after the resource, on port 3000, and registers in the proxy through the admin API: the servers live in the database, not in `config.yaml`, and their tokens are encrypted with the salt key. Each has a network policy that admits only the proxy (see [App Notes](app-notes.md#litellm) for each server's egress).

### UniFi policy gates

The server is read-only: `UNIFI_NETWORK_READ_ONLY=true` refuses every write, and the gateway account it signs in with is view-only. The gates below apply once both are lifted, and stay set so that doing so opens only what they allow.

`unifi-network-mcp` checks a gate before every write, named `UNIFI_POLICY_NETWORK_<CATEGORY>_<ACTION>`, with `CREATE`, `UPDATE` or `DELETE` as the action. Every gate the server has is set in [`litellmmcpserver.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/litellm/mcp/servers/unifi-network/litellmmcpserver.yaml), `"false"` for the two groups of categories below and `"true"` for the rest. Opening or closing a category is a change between the two in Git, for every action it has.

- **A gate not set allows.** The server checks the category's gate, then `UNIFI_POLICY_NETWORK_<ACTION>`, then `UNIFI_POLICY_<ACTION>`, and allows when none is set. A category a new version adds is open until it gets a gate here: the server logs a warning at startup for a gate variable it doesn't know, not for a category without one.
- **`UNIFI_NETWORK_READ_ONLY=true` wins over every gate.**
- **Writes ask first by default.** A write tool called without `confirm: true` returns a preview of the change; an agent repeats the call to apply it. It is no barrier against an agent, only against a mistaken call.
- **The categories that reach past the house are closed:** `PORT_FORWARDS`, `FIREWALL_POLICIES` (firewall groups and zones too), `NAT_RULES`, `ACL_RULES`, `NETWORKS`, `ROUTES`, `TRAFFIC_ROUTES` and `OON_POLICIES` (both route clients out through a WAN or VPN), `VPN_SERVERS`, `VPN_CLIENTS`, `GATEWAY_SETTINGS` (UPnP, which lets any LAN device open a port forward, and geo-IP filtering) and `SYSTEM` (the IPS and its suppressions, next to backups and mDNS). A change there can expose a service to the internet, route traffic around the gateway's rules or weaken what inspects it. Make those changes in the UniFi app. Open by their gates, and close to this line: `DNS` (a local record can point a LAN name at an outside address) and `DYNAMIC_DNS`.
- **WiFi, devices, switches, clients and vouchers are closed too:** `WLANS` (AP groups too), `DEVICES`, `SWITCH`, `CLIENTS` and `VOUCHERS`. A change there can cut the house off, let someone in or restart hardware. The gates are per category, so this also closes harmless writes such as renaming a client or locating a device. Reading them is not gated.
- **Close a category by setting its gates to `"false"`, never by deleting them.** A missing gate allows. For the same reason, an action a new version adds to a closed category (a `ROUTES_DELETE`) is open until it gets a `"false"` gate here.
- **The list comes from the image.** To see a new version's gates, read `permission_category` and `permission_action` from `unifi_network_mcp/tools_manifest.json` in it, with `categories.py`'s map from category to name.

### Prompt injection

Some servers return text nobody here wrote, and others act on the house and the cluster. `unifi_network` only reads, so it is in neither column. A team with both lets that text steer the actions: a web page or a repository can hide instructions for the model ("turn off the alarm", "suspend this Kustomization"), and models sometimes follow them.

| Brings in outside text | Acts |
| --- | --- |
| `kagi` (web pages), `kubesearch` (other people's repositories), `context7` (third-party library docs) | `home_assistant` (devices and configuration), `flux_operate` (reconcile, suspend, scale down, restart, delete a pod) |

Both teams have both, deliberately:

- **`claude-code`** has `kubesearch`, `context7`, `home_assistant` and `unifi_network`. Claude Code asks before each tool call unless it has been allowed, so a person sees the action first. An "always allow" for a `home_assistant` tool gives that up.
- **`hermes`** has every server but `home_assistant`, and is meant to run without anyone watching. Its Home Assistant is `home_assistant_read`, so an injected instruction can't switch a device or change the configuration. The network it can only read. On the cluster, the [admission policies](#fixing-the-cluster-through-an-agent) bound it to suspending, scaling down, restarting or deleting pods: enough to take an app offline, not to change what runs.

What limits the damage:

- **Little can be sent out from the cluster.** Every server pod except Homepage's has an egress policy, and so do the proxy and the Hermes pod, so an injection can't send a credential or what a tool read anywhere a policy doesn't name. Hermes' wide exceptions are GitHub and sending Signal messages through `signal-cli` (see [App Notes](app-notes.md#signal-cli)). The gateway is outside the cluster, and `unifi_network` is [read-only](#unifi-policy-gates): it can't open a way out of, or into, the house.
- **The cluster can't be rewritten.** The `flux_operate` admission policies hold for every request, injected or not; `kubectl` only reads.
- **Only the LAN, the tailnet and the cluster reach the servers that act**, or any server that reveals more than public data. A team key used from anywhere else doesn't see them; see [Who may call which servers](#who-may-call-which-servers).
- **Home Assistant is as safe as its user** for `claude-code`'s `home_assistant`. The token's user decides what an injected instruction can reach: an ordinary user keeps the configuration out of reach, though devices still answer. `home_assistant_read` uses the same token, so for Hermes ha-mcp's read-only mode is the limit.

**The `hermes` team keeps both kinds, and the risk is accepted:** an injected instruction in what `kagi`, `kubesearch` or `context7` return can make Hermes nudge the cluster, with nobody approving the step; the house and the network it can only read. It is accepted for an agent that needs to look things up to do ops work. What limits it is the list above; the ways to close it are below.

Hermes adds risks of its own, accepted with it:

- **It has a shell in its own pod.** Injected text can run commands there, not only call tools, so `hermes-egress` is what holds: LiteLLM, Pocket ID, `models.dev`, Hermes' catalogs, and GitHub for installing tools with mise, no other web access. GitHub is also a place an injection that brings its own token could push data to.
- **Its LiteLLM key is readable from that shell**: the named profiles read it as a file. The key reaches only the proxy, which is on `envoy-internal`, not the internet.
- **Whoever signs in to its UI gets the whole agent**, shell and key included. Its Pocket ID client goes to the admin group only.
- **A second, read-only key for it protects little** while the key it uses for its work can act on the cluster: an injection steers the agent, not the key.

To close it rather than limit it, give a team that acts no server that brings in outside text (drop `kagi`, `kubesearch` and `context7` from `hermes`).

### Who may call which servers

**A server is internal unless everything it returns is public anyway.** Read-only is not enough: logs, ConfigMaps and the cluster's traffic map are worth having to anyone holding a leaked team key on another network. An internal server has `available_on_public_internet: false` (in `params`), and LiteLLM then serves it only to a caller whose address is in `mcp_internal_ip_ranges`, on top of the team check. A caller from anywhere else gets the team's other servers, and the internal ones are left out of its tool list rather than refused.

| Server | Available | Why |
| --- | --- | --- |
| `flux_operate`, `home_assistant` | Internal only | They act on the cluster and the house |
| `unifi_network` | Internal only | The network's layout, its clients and what they talk to |
| `home_assistant_read` | Internal only | Who is home, when, and what every device is doing |
| `flux`, `kubectl` | Internal only | Pod logs, ConfigMaps, environment values and every workload: a map of the cluster |
| `kguardian` | Internal only | Who talks to whom, and each pod's syscalls |
| `alertmanager` | Internal only | What is broken right now, and what has been silenced |
| `homepage` | Internal only | Internal addresses and how the dashboard is set up |
| `context7`, `kagi`, `kubesearch` | Anywhere the key is used | Public data only: library docs, web search, public repositories and kubesearch.dev |

- **`mcp_internal_ip_ranges`** is `10.10.0.0/24` (the LAN, where Claude Code runs) and `10.42.0.0/16` (the pod network). It replaces LiteLLM's default, every private range, so the IoT, guest and other VLANs are outside it.
- **The tailnet arrives as the pod network.** The Tailscale `subnet-router` Connector rewrites the source of what it forwards to its own pod address, so a workstation on the tailnet passes as `10.42.x`. So does every pod in the cluster, Hermes included, which calls the proxy's Service directly.
- **The client address comes from `X-Forwarded-For`, counted from the right.** A LAN client reaches the proxy through `envoy-internal`, which keeps the client's own address (its access log shows `downstream_remote_address` as e.g. `10.10.0.80`) and appends it to the header. `mcp_trusted_proxy_ranges` (the pod network, where Envoy runs) makes LiteLLM trust the header, and `mcp_xff_num_trusted_hops: 1` takes its last entry, the one Envoy wrote: an address a client puts in the header itself is ignored.
- **Without `mcp_trusted_proxy_ranges`, every caller counts as outside**, because `use_x_forwarded_for` is on and LiteLLM won't trust a header from an unknown peer. Remove it and the internal servers disappear for everyone.
- **A server is reachable from anywhere by default.** A new server gets `available_on_public_internet: false` unless it only returns public data, and goes in the table above.

To let another network in, add its range to `mcp_internal_ip_ranges`; a client that reaches the proxy through something other than Envoy also needs that hop's range in `mcp_trusted_proxy_ranges`.

## Fixing the cluster through an agent

`flux_operate` runs flux-operator-mcp with its write tools on, for fixing the cluster away from a workstation: reconcile, suspend and resume Flux objects, apply a manifest, delete a resource. The Flux controllers deploy whatever a Flux object points at with their own rights, and a Deployment's image runs with that app's Secrets, so a free patch to either would be cluster-admin. The server itself doesn't limit what its tools do; the cluster does, in [`mcp/servers/flux-operate`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/litellm/mcp/servers/flux-operate):

| Layer | Allows |
| --- | --- |
| `flux-mcp-read` and `view` | get, list and watch on what troubleshooting needs, pod logs included; no Secrets and no exec |
| `flux-operate-mcp` (role) | `patch` on Kustomizations, HelmReleases and sources, `patch` on Deployments and StatefulSets, `delete` on pods. No `create` anywhere, and no Flux object can be deleted (deleting a Kustomization prunes its whole app, PVCs included) |
| `flux-operate-mcp-flux-objects` (admission policy) | On Flux objects only `spec.suspend` and the `reconcile.fluxcd.io/*` annotations (reconcile, force, reset) may change |
| `flux-operate-mcp-workloads` (admission policy) | On Deployments and StatefulSets only `spec.replicas`, and only downward, and the pod template's `kubectl.kubernetes.io/restartedAt` annotation (a rollout restart) may change |

Labels, owner references and finalizers stay as they are. Both admission policies match on the service account's user name, `system:serviceaccount:ai:flux-operate-mcp`, so nothing else is affected, and both fail closed.

That covers reconciling, suspending and resuming, scaling down and restarting, and deleting a stuck pod for its controller to recreate. Scaling back up is refused: that, and anything that loses data or can't be undone (deleting a PVC, a Flux object), stays a job for a workstation. Anything more is refused by the API server, and the refusal names the policy. A tool that needs more belongs in Git, not in a wider role.

`flux-mcp-read` lists API groups one by one. RBAC can only add, so a wildcard would include Secrets. It covers every group the cluster serves except `certificates.k8s.io`, `generators.external-secrets.io`, `litellm.home-operations.com`, `flowcontrol.apiserver.k8s.io`, `storagemigration.k8s.io` and `hermes.ai`, and the three that have nothing to list (`authentication.k8s.io`, `authorization.k8s.io`, `external.metrics.k8s.io`). A new CRD group is invisible to `flux`, `flux_operate` and `kubectl` until it is added there.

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

## Hermes

[Hermes](https://github.com/NousResearch/hermes-agent) is a self-hosted agent that runs all the time, in [`kubernetes/apps/ai/hermes`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/hermes): chat from a browser or an app, scheduled jobs, memory, skills and a shell in its own pod. The web app is `https://hermes.${DOMAIN_CLUSTER}` (port 9120), and the address Hermes Desktop and the mobile apps connect to; the admin dashboard is `https://hermes-admin.${DOMAIN_CLUSTER}` (port 9119). Both are on `envoy-internal` only, and both sign in through Pocket ID with Hermes' own OIDC login, not at the gateway (see [App Notes](app-notes.md#hermes)).

It calls models and MCP servers only through LiteLLM's Service, with the `hermes` key (team `hermes`): its models and the team's MCP servers, `flux_operate` included. Its address is in the pod network, so it gets the internal MCP servers ([Who may call which servers](#who-may-call-which-servers)). Hermes is the agent for ops work on the cluster, the network and Home Assistant. What it can do to the cluster is limited in the cluster itself (see [Fixing the cluster through an agent](#fixing-the-cluster-through-an-agent)). Its Kustomization depends on `litellm-operator` for its key's CRD and on `rook-ceph-cluster` for its volume; `signal-cli`, its Signal daemon, on `rook-ceph-cluster` only.

`/etc/hermes/config.yaml` (from `app/resources/config.yaml`) is a read-only overlay that wins over every profile: sign-in, addresses, the terminal, cron reports that replies can continue, and the switched-off fetches. Everything else lives on the `hermes` volume at `/opt/data`, backed up hourly by kopiur. Providers and MCP servers have to live in each profile itself: declared in the overlay, every save in the dashboard strips them from the profile. So the `setup` init container ([`app/resources/setup.sh`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/hermes/app/resources/setup.sh)) runs the image's config migration, creates the named profiles listed in `HERMES_PROFILES` (now `ops`) if they don't exist yet, and points the default profile and those at LiteLLM with Hermes' own CLI (`hermes config set`), before the gateway starts:

| Setting | When |
| --- | --- |
| `providers.litellm` (the proxy's `/v1`, `key_env: LITELLM_API_KEY`, model discovery) and `mcp_servers.litellm` (`/mcp/`, the key as `x-litellm-api-key`, `connect_timeout: 120`, since a cold tool list through LiteLLM can pass the default 30 seconds) | Every start: Git wins over changes in the dashboard |
| `secrets.command` (named profiles only): reads the key from `/mnt/secrets/litellm/api-key` | Every start |
| `timezone`: `${CLUSTER_TIMEZONE}` | Every start |
| `model.provider: custom:litellm`, `model.default: chatgpt/sol`, `model.base_url`, `model.context_length: 272000` | Only while the profile doesn't use LiteLLM yet, so a model picked in the dashboard survives restarts |

`model.context_length` is the LiteLLM model's `maxInputTokens`: Hermes can't read a context length from the proxy. To start the model settings over, set `model.provider` to anything else and restart. `hermes mcp test litellm` (run in the pod with `HOME` set to `/opt/data`) lists the tools Hermes gets through the proxy; add `-p ops` for the named profile.

**The `wait-mcp` init container holds the gateway back until every MCP server answers.** Hermes lists its MCP tools once, when it starts, and LiteLLM's tool list leaves out a server it can't reach without failing, so a gateway that starts while one is down runs without that server's tools until its next restart ([KB-001](../../operations/troubleshooting/kb/001-hermes-missing-mcp-tools.md)). [`wait-mcp.py`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/hermes/app/resources/wait-mcp.py) asks LiteLLM for the tool list with the `hermes` key every 10 seconds until every server in the response's `litellm.ai/server_outcomes` says `ok`. Which servers those are comes from the team's `mcpServers`, so a new server needs no change here. After 5 minutes (`WAIT_MCP_TIMEOUT`) it lets Hermes start anyway and logs the servers still down (`kubectl -n ai logs deploy/hermes -c wait-mcp`): a server outside the cluster that is down shouldn't keep Hermes from starting.

The gateway serves every profile from one process (`gateway.multiplex_profiles`), and to keep their credentials apart a named profile never reads them from the pod's environment, only from its own `.env` and secret sources. The default profile uses the `LITELLM_API_KEY` environment variable; the named ones get the same `hermes` key from the `hermes-litellm` Secret, mounted at `/mnt/secrets/litellm`, through the `secrets.command` helper above, so a key rotation by the operator reaches them on the next start. All profiles share the key and so the same models and MCP servers.

To add a profile, add its name to `HERMES_PROFILES` in the HelmRelease. Removing a name leaves the profile in place; delete it by hand with `hermes profile delete <name>`. A profile's persona, skills and scheduled jobs live in Git, in [`resources/profiles/<name>/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/ai/hermes/app/resources/profiles), each file listed in the `hermes-profiles` ConfigMap as `<name>.SOUL.md`, `<name>.skill.<skill>.md` or `<name>.cron.yaml`. On each start, `setup.sh` copies the persona and the skills (into the `homelab` skill category, which it also clears of skills that aren't in Git, and locks each one with `hermes curator lock` so the agent can't change it between restarts) and has the profile's open sessions rebuild their system prompt when either changed; [`cron-sync.py`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/ai/hermes/app/resources/cron-sync.py) creates or updates the jobs by name. Git wins: an edit in the dashboard lasts until the next restart. A job removed from the file stays until `hermes -p <name> cron remove <id>`. A profile with jobs has `CRON_DISABLED_TOOLSETS` (code execution, the browser, image and speech generation, vision, computer use, delegation) switched off for its scheduled runs only; its chats keep them.

**`ops` reports over Signal:** a full check at 07:30 that always reports and says what is new, still open or resolved since the previous morning's report, a network check at 07:45 that always reports too, an alert watch every two hours from 09:00 to 21:00, and a network watch a quarter of an hour after each alert watch. Both watches stay silent unless something changed. A run that couldn't read what it needed starts its reply with `[CRON_FAILURE]`, which Hermes records as a failed run and still delivers, so a broken check never passes for a quiet one. A finding from a check the skill no longer has, such as kguardian's vulnerability scan, isn't a failure: the next report lists it once as no longer tracked and drops it. A run that fails outright sends a one-line failure notice instead, without the model, and repeats it every six hours while the job keeps failing. They run on `chatgpt/` models (Sol and Luna), so they count against the ChatGPT plan's usage limits rather than the `hermes` team's budget. A watch missed while the pod was down is skipped rather than caught up: one fired during startup fails with `Gateway starting: deadline`. The model has to drive Hermes' deferred tools (`tool_search`, then `tool_call` with the exact name) without help: `MiniMax-M3.1-Flash` couldn't, and put resource names into the tool name until Hermes stopped the run.

**The network check reads UniFi and changes nothing.** The `homelab-network` skill covers both internet uplinks, UniFi devices, high-severity events, threat alerts, exposure (port forwards, UPnP, threat detection) and changes from the audit log, switch ports and new clients. It traces a threat alert to the traffic behind it first, because most are an answer to a request one of our own devices made. The usual state is written into the skill: the number of devices, the speed of each port that matters, and the known noise. Change it there when the network changes, or the check reports the difference every day. The server and its gateway account are both [read-only](#unifi-policy-gates). The network watch runs only the skill's Quick watch section: high-severity events, the traffic behind threat alerts, and unexpected access or changes in the audit log, over the last three hours. It leaves outages to the Prometheus alerts, which the alert watch reads. The morning check covers the night. Neither checks backups: listing them needs a Full Admin account, so look at the UDM's (Control Plane > Backups) in the UniFi app.

**Reply to a report to dig into it.** The reports number their findings, worst first. Replying `investigate 2` on Signal (`investigate N2` for the latest network report, from the check or the watch) runs the `homelab-investigate` skill on that finding, in a chat on the chat model: what changed in Git and on the cluster before it started, live state against Git, logs from that window, then release notes. It ends with the cause, how sure it is, and a `Fix:` brief to paste into a coding agent. The reply works because `cron.mirror_delivery` in the overlay adds each delivered report to the Signal chat's history; without it Hermes has no record of what it sent. The scheduled runs only triage, so the deep dive costs nothing until you ask for one. The chat resends its whole history to the model on every reply, and Hermes only compacts it near 75% of the window: send `/new` once an investigation is done, so its tool output isn't paid for again on the next reply. A `[SILENT]` watch isn't delivered, so it adds nothing.

**The agent can't change its skills, but it can suggest a change.** Each skill tells it to end a report with one `Skill suggestion:` line when a run showed that the skill itself is wrong or incomplete. It suggests a change once and keeps it in memory; you make it in Git.

**Scheduled jobs run in local time**, since they are set by a person on the wall clock: `setup.sh` sets every profile's `timezone` to `${CLUSTER_TIMEZONE}` on each start. Hermes reads it from the profile's own `config.yaml`; the `HERMES_TIMEZONE` variable would only reach the default profile, and without either it runs its clock and cron in UTC. The pod has no `TZ`, so its logs stay in UTC.

The `ops` profile also talks Signal, through the [signal-cli](app-notes.md#signal-cli) daemon in the same namespace: only the owner may message it (allowed by number and by Signal UUID), and `--deliver signal` sends a cron report to the owner. Hermes keeps no internet access for this; only signal-cli reaches Signal's servers.

The terminal has [mise](https://mise.jdx.dev) for installing CLI tools: its binary comes from the `ghcr.io/jdx/mise` image, mounted as an image volume at `/opt/mise`, and tools, shims and the global config live on the volume. The `MISE_*` directories are fixed in the pod's environment, so every profile shares one install. Downloads may only come from GitHub (see [App Notes](app-notes.md#hermes)), so tools that GitHub releases or the aqua registry serve install, and tools from other hosts don't. mise calls GitHub's API without a token, which allows 60 requests an hour. `MISE_PROMPT=0` makes mise treat every question it would ask (a trust prompt, a confirmation, a picker) as declined, so a command the agent runs in a pseudo-terminal fails with an error it can read instead of waiting until it times out.

## Network

The proxy holds every provider key, so `litellm-egress` is its egress allowlist (see [network policies](../../infrastructure/networking/network-policies.md)). It is egress-only: the gateway, Prometheus and the operator still reach the proxy. The proxy may connect to:

| Destination | Port | Why |
| --- | --- | --- |
| CoreDNS (`kube-dns`) | 53 | Name lookups |
| `litellm-postgres` | 5432 | Its database |
| `litellm-dragonfly` | 6379 | Its response cache and router state |
| `10.10.2.100/32` | 443 | Traefik on the NAS, in front of llama.cpp |
| `api.anthropic.com` | 443 | `anthropic/` |
| `api.minimax.io` | 443 | `minimax/` |
| `api.openai.com` | 443 | `openai/` |
| `api.typesafe.ai` | 443 | `typesafe/` |
| `chatgpt.com` | 443 | `chatgpt/`: the Codex backend |
| `generativelanguage.googleapis.com` | 443 | `gemini/` |
| `auth.openai.com` | 443 | `chatgpt/`: the device login and token refreshes |
| MCP server pods | 3000 | The operator-run [MCP servers](#mcp-servers) (`app.kubernetes.io/component: mcp-server`) |
| `kguardian-llm-bridge` | 8080 | The `kguardian` MCP server, in `observability` |
| `mcp.context7.com` | 443 | The `context7` MCP server |
| `mcp.kagi.com` | 443 | The `kagi` MCP server |
| `envoy-external` pods | 10443 | Pocket ID, for the Admin UI login: the token and userinfo calls |

- **Hostnames are allowed through Cilium's DNS proxy.** The `dns` rule on the CoreDNS entry sends the proxy's lookups through it, and Cilium then allows the addresses an allowed name resolved to. That is why CoreDNS runs without `autopath` (see [kube-system](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)).
- **Pocket ID is reached through the gateway, not by name.** In the cluster, `${DOMAIN_ID}` resolves to the `envoy-external` LoadBalancer address (external-dns-unifi writes it to the LAN DNS), and Cilium translates that address to the gateway's pods, on the listener's container port 10443, before the policy sees it. A `toFQDNs` rule for it would never match. The rule lets the proxy reach every route on `envoy-external`, all of them public anyway.
- **Everything else is dropped**, and the request times out in LiteLLM. `CiliumEgressPolicyDenied` fires on every drop, naming the pod and the destination; `just k8s cilium drops ai` shows them as they happen.
- **A new destination needs a rule here first:** a provider host, a hosted MCP server, Traefik moving to another address.

## Workstation setup

Claude Code on a workstation uses the `claude-code` key, on Windows and in WSL2. It reaches every server of its [team](#keys-and-teams), Home Assistant included.

A `PushSecret` copies the key to the 1Password item `claude-code-litellm` in the `homelab` vault. Whoever reads that vault can use the key, and so control Home Assistant: see [who reads it](../../infrastructure/architecture/secrets.md).

On the workstation, the key is kept in Windows Credential Manager. Claude Code runs [`litellm-key.ps1`](https://github.com/qnimbus/home-lab/blob/main/scripts/litellm-key.ps1) at every connection (`headersHelper`), and the script reads the key from there. Claude Code's settings never contain the key, and 1Password asks only when you store it.

1. Copy the script to your Windows profile, from the repository's folder in PowerShell 7:

    ```powershell
    Copy-Item scripts/litellm-key.ps1 $HOME/.claude/
    ```

2. Store the key, and approve the 1Password prompt:

    ```powershell
    pwsh -NoProfile -File $HOME/.claude/litellm-key.ps1 -Refresh
    ```

3. Add LiteLLM to Claude Code. `--scope user` makes it available in every project. Replace `<name>` with your Windows user name.

    On Windows:

    ```powershell
    claude mcp add-json --scope user litellm '{"type":"http","url":"https://litellm.cluster.vwn.io/mcp/","headersHelper":"pwsh -NoProfile -NonInteractive -File C:/Users/<name>/.claude/litellm-key.ps1"}'
    ```

    In WSL2:

    ```bash
    claude mcp add-json --scope user litellm '{"type":"http","url":"https://litellm.cluster.vwn.io/mcp/","headersHelper":"/mnt/c/Users/<name>/AppData/Local/Microsoft/WindowsApps/pwsh.exe -NoProfile -NonInteractive -File C:/Users/<name>/.claude/litellm-key.ps1"}'
    ```

4. Check it: `claude mcp get litellm` shows `Connected`, and `/mcp` in a session shows the tools. `claude mcp get` can add `tools fetch failed`: listing the 180 tools took between 4 and 20 seconds when measured, which can be longer than that check waits. Sessions load the tools in the background.

To offer Claude Code one server instead of all of them, put the server's name in the URL: `https://litellm.cluster.vwn.io/unifi_network/mcp` gives only the UniFi tools, and LiteLLM refuses calls to another server's tools on it. This limits the connection, not the key: a program that reads the key can still use every server.

- **After the key changes, run step 2 again.** One run covers Windows and WSL2.
- **Any program that runs as you can read the key.** Credential Manager encrypts it for your Windows account on this computer. That keeps out other accounts and a copied disk, not your own programs.
- **Why not read 1Password at every connection:** Claude Code stops the command after 10 seconds, too soon to approve a prompt.
- **WSL2 needs that path to `pwsh.exe`.** It is the alias of PowerShell 7 from the Microsoft Store. Windows PowerShell 5.1 refuses script files by default.

A client that only speaks stdio (Claude Desktop) reaches the same URL through `npx mcp-remote <url> --header ...`.

## Monitoring

The `prometheus` callback (`litellmSettings.callbacks`) exposes request, token, spend, latency and deployment-health metrics on `/metrics/`, and the `litellm` `ServiceMonitor` scrapes them with the `litellm-prometheus` key (see [App Notes](app-notes.md#litellm) for why not the master key). Spend per key and team is also in the Admin UI.

`litellm-rules` (`app/prometheusrule.yaml`) alerts through Alertmanager, as the rest of the cluster does. LiteLLM's own e-mail alerts are off: it mails only a user's own address, and the operator's keys belong to users without one, so they would send next to nothing.

- **`LiteLLMModelFailing`**: at least 3 failed calls to one model in 30 minutes, and none succeeded. Errors the caller causes (`400`, `404`, `422`) don't count; an expired or out-of-credit provider key (`401`, `403`, `429`) and an outage do.
- **`LiteLLMTeamBudgetLow`** and **`LiteLLMKeyBudgetLow`**: less than 20% of a team's or key's `maxBudget` left, for 15 minutes.

LiteLLM sets the budget gauges when a request from that team or key comes in, so a team appears only once it has spent something, and after a restart only once it is used again. The gauge also keeps its last value until the next request: an alert can stay firing after the budget period has reset, until the team or key is used again.

## Changing things

Add a model
:   Add a `LiteLLMModel` in its own file under `app/models/<provider>/` and to that folder's `kustomization.yaml`. A new provider is a new folder, listed in `app/models/kustomization.yaml`. A new provider host also needs a `toFQDNs` entry in `litellm-egress` first, and its API key a field in the `litellm` item. Give every new provider API key a spend limit in the provider's console before it goes into 1Password: it caps what a stolen key can cost, whatever else fails. Then add the model to the keys that should use it.

Add an MCP server
:   Add a folder under `litellm/mcp/servers/<name>/` with its `LiteLLMMCPServer`, plus its ExternalSecret, RBAC and egress policy when it needs them, and the folder to `litellm/mcp/kustomization.yaml`. A hosted server needs its host as a `toFQDNs` entry in `litellm-egress`. A server the operator runs listens on port 3000, which `litellm-egress` already allows, and gets its own policy like `flux-mcp`'s: in only from the proxy, out only to what it needs; add it to the [network policies](../../infrastructure/networking/network-policies.md) page. Set `available_on_public_internet: false` unless it only returns public data, and add a row under [Who may call which servers](#who-may-call-which-servers). Then add its alias to the `mcpServers` of each team that should get it, after reading [Prompt injection](#prompt-injection). Write tools need more than a read-only server: a narrow role and an admission policy that limits which fields it may change.

Add a consumer app
:   Add a `LiteLLMVirtualKey` with `proxyNamespace: ai`, `proxyRef: litellm` and only the models it needs to the app's `app/` folder, read the Secret into the app, point it at `http://litellm.ai.svc.cluster.local:4000/v1`, and add `dependsOn: litellm-operator` (namespace `ai`) to its `ks.yaml`.

Change `litellm-secret`
:   The operator doesn't roll the Deployment on Secret changes. After the ExternalSecret has refreshed, delete the pod: `kubectl -n ai delete pod -l app.kubernetes.io/name=litellm`.
