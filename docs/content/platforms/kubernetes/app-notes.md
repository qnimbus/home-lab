---
description: Per-app settings, operating notes and gotchas the manifests don't show
---

# App Notes

Notes on apps where the manifests don't tell the whole story: settings kept
in the app's own UI or database, commands for operating it, and the reasons
behind values that look arbitrary. Grouped by namespace, in the order of
[Applications](applications.md), each starting with how its apps sign in. An
app without a note here has nothing worth saying beyond its manifests and its
namespace's README.

A namespace that is one piece of the infrastructure, such as storage or
secrets, is documented on that subject's Infrastructure page. Its section here
keeps the sign-in table and links there.

## ai

| App | Sign-in |
| --- | --- |
| [Hermes](#hermes) | Its own OIDC login, through Pocket ID, for the web app and the dashboard |
| [LiteLLM](#litellm) | Its own OIDC login, through Pocket ID, for the Admin UI; the API and `/mcp/` take keys |
| [signal-cli](#signal-cli) | No route; only the Hermes pod may call it |

How the gateway, the models, the keys and the MCP servers fit together is on the [AI](ai.md) page.

### LiteLLM

- **Sign-in.** The Admin UI signs in through Pocket ID, with the OIDC client `LiteLLM` (callback `https://litellm.${DOMAIN_CLUSTER}/sso/callback`, PKCE on). The `GENERIC_*` variables on the `LiteLLMProxy` configure it, with endpoints from `https://${DOMAIN_ID}/.well-known/openid-configuration`; the client's ID and secret are `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the `litellm` 1Password item.
    - **The login page goes straight to Pocket ID** (`auto_redirect_ui_login_to_sso`), and **no username or password works for `/login`**: not the master key, not a database user. `disable_password_login_when_sso_enabled` blocks every password, but LiteLLM applies it only while the SSO settings are complete. `disable_env_credential_login` blocks the master key and `UI_USERNAME`/`UI_PASSWORD` unconditionally, so a missing client ID or secret doesn't bring the master-key login back.
    - **The role comes from the custom claim `litellm_role`** (`GENERIC_USER_ROLE_ATTRIBUTE`), set on the user or group in Pocket ID: `proxy_admin` for full access. It is read on every sign-in and overrides the role in the database, so change it in Pocket ID, not in the Admin UI. Without the claim a user keeps their stored role, and a new one gets `internal_user_viewer`.
    - **Without a licence, LiteLLM refuses a new SSO user once its user table counts 5.**
    - **The master key still authenticates the API** (`Authorization: Bearer <master key>`): the operator and `LiteLLMVirtualKey`s are unaffected.
    - **If Pocket ID is down,** the UI is unreachable but the API isn't. To get the UI back, remove `auto_redirect_ui_login_to_sso`, `disable_env_credential_login` and `disable_password_login_when_sso_enabled` from the `LiteLLMProxy` and log in as `admin` with the master key.
- **`litellm-secret`** comes from the 1Password item `litellm`, every field prefixed with `LITELLM_`:

    | Field | Secret key | For |
    | --- | --- | --- |
    | `MASTER_KEY` | `LITELLM_MASTER_KEY` | Admin API and UI; must start with `sk-` |
    | `SALT_KEY` | `LITELLM_SALT_KEY` | Encrypts the credentials in the database |
    | `ANTHROPIC_API_KEY` | `LITELLM_ANTHROPIC_API_KEY` | `anthropic/` models |
    | `MINIMAX_API_KEY` | `LITELLM_MINIMAX_API_KEY` | `minimax/` models |
    | `OPENAI_API_KEY` | `LITELLM_OPENAI_API_KEY` | `openai/` models |
    | `GEMINI_API_KEY` | `LITELLM_GEMINI_API_KEY` | `gemini/` models: a Google AI Studio key on a Cloud project with billing |
    | `TYPESAFE_API_KEY` | `LITELLM_TYPESAFE_API_KEY` | `typesafe/` models |
    | `CONTEXT7_API_KEY` | `LITELLM_CONTEXT7_API_KEY` | The `context7` MCP server |
    | `KAGI_API_KEY` | `LITELLM_KAGI_API_KEY` | The `kagi` MCP server |
    | `DRAGONFLY_PASSWORD` | `LITELLM_DRAGONFLY_PASSWORD` | `litellm-dragonfly`'s password; also `password` in `litellm-dragonfly-secret` |
    | `OIDC_CLIENT_ID` | `LITELLM_OIDC_CLIENT_ID` | The Admin UI's Pocket ID login |
    | `OIDC_CLIENT_SECRET` | `LITELLM_OIDC_CLIENT_SECRET` | The same |

    **Never change the salt key once the database holds data.** The proxy doesn't restart on Secret changes: see [Change `litellm-secret`](ai.md#changing-things).

- **The Dragonfly cache has a password** (the component's `authentication`): it holds prompts and answers, and the cluster has no default-deny. `DRAGONFLY_PASSWORD` reaches Dragonfly as `litellm-dragonfly-secret` and the proxy through `litellm-secret`. Dragonfly serves `/metrics` without it, so its PodMonitor needs none.
- **The route must not be named `litellm`.** The route is our own `httproute.yaml`, not the CR's `route` field, like every other app. With `route` unset, the operator deletes any HTTPRoute named after the proxy on every reconcile, whoever created it, so ours is `litellm-internal`. Homepage finds a route's pods by its name, so the route sets `gethomepage.dev/pod-selector` to the proxy's labels. MCP servers aren't affected: for those the operator deletes only the objects it owns.
- **The token volume is `ReadWriteOnce`**, and the operator's Deployment rolls out with a surge pod (it has no `strategy` field). A required `podAffinity` on the proxy's own labels keeps the new pod on the old pod's node, where the volume can attach; anywhere else it would wait on a Multi-Attach error. With no proxy pod running (first start, a drain) the scheduler places it anywhere. `fsGroup: 65532` makes the volume writable for the image's user, and the backup mover runs as the same user.
- **The pod gets no service account token** (`automountServiceAccountToken: false`): it never talks to the Kubernetes API, so a compromised image can't either.
- **`LITELLM_OFFLINE_MODE`** makes LiteLLM use its bundled model cost map and skip every fetch of its own (cost map, Admin UI news and release check, HIBP, tokenizers). **`CHECKPOINT_DISABLE`** stops the Prisma CLI's version check and telemetry at startup. With both, the proxy only ever connects to what its config names, which is what the egress policy relies on.
- **`trusted_proxy_ranges`** is the pod network: Envoy appends the client's address to `X-Forwarded-For`, and the Admin UI's login throttle uses it. MCP has its own copy of the setting, `mcp_trusted_proxy_ranges`; see [Who may call which servers](ai.md#who-may-call-which-servers).
- **`/metrics` needs an admin key.** An ordinary virtual key gets a 401. Prometheus scrapes with the `litellm-prometheus` `LiteLLMVirtualKey`, which belongs to the LiteLLM user `prometheus` with the role `proxy_admin_viewer`: it can read everything an admin can, but gets a 403 on every model call and every write. Not the master key: the Prometheus Operator copies a scrape credential into Prometheus's config, and Prometheus has no egress policy.
    - **The `prometheus` user is only in the database.** The operator has no CRD for users, so it was created once through the API. After a fresh database (a `components.postgres/cnpg=init` bootstrap, not a restore), create it again before the key:

        ```bash
        curl -s -X POST -H "Authorization: Bearer <master key>" -H "Content-Type: application/json" \
          https://litellm.cluster.vwn.io/user/new \
          -d '{"user_id": "prometheus", "user_role": "proxy_admin_viewer", "auto_create_key": false}'
        ```

        If the key was created first, the user gets an ordinary role and the scrape fails with a 401: set the role with `/user/update` instead (same body without `auto_create_key`).

    - **When the key and the ServiceMonitor are created together** (a fresh bootstrap, a recreated key), the Prometheus Operator can see the ServiceMonitor before the `litellm-prometheus` Secret exists. It rejects it (an `InvalidConfiguration` event on the ServiceMonitor) and doesn't look again when the Secret appears, only at its next sync. To force one: `kubectl -n observability rollout restart deploy/kube-prometheus-stack-operator`.
- **Treat every LiteLLM release as untrusted.** Upstream once shipped a release that stole credentials and loaded remote code ([BerriAI/litellm#47826](https://github.com/BerriAI/litellm/issues/47826)), and deleted the tag within hours. Renovate holds LiteLLM releases for three days (`.renovaterc.json5`), which only works on the Docker Hub image (`docker.io/litellm/litellm`): GHCR gives Renovate no release timestamps. Never add an automerge rule for it. Both registries carry the same digest, signed by BerriAI's release workflow; check a new one with:

    ```bash
    cosign verify docker.io/litellm/litellm:<tag> \
      --certificate-identity https://github.com/BerriAI/project-releaser/.github/workflows/release.yml@refs/heads/main \
      --certificate-oidc-issuer https://token.actions.githubusercontent.com
    ```

- **Don't remove the egress policy, its alert or the release hold without a replacement.**
- **Each MCP server pod has a policy in both directions** (see [network policies](../../infrastructure/networking/network-policies.md)), named after the server:
    - **In:** only the proxy, on port 3000. Team permissions exist only in LiteLLM, so a pod that called a server directly would get every tool it has; `alertmanager`, `flux`, `flux_operate`, `kubectl`, `home_assistant`, `home_assistant_read` and `kubesearch` have no authentication of their own. Nothing else reaches these pods, `kubectl port-forward` included: test through the proxy. A blocked caller fires `CiliumIngressPolicyDenied`.
    - **Out:** `alertmanager-mcp` only CoreDNS and `GET /api/v2/...` on Alertmanager's port 9093; `flux-mcp`, `flux-operate-mcp` and `kubectl-mcp` only the API server; `home-assistant-mcp` and `home-assistant-read-mcp` only Home Assistant's port 8123, by address; `kubesearch-mcp` CoreDNS and GitHub (`github.com`, `api.github.com`, `*.githubusercontent.com`); `unifi-network-mcp` only CoreDNS and the gateway. A blocked connection fires `CiliumEgressPolicyDenied` like the proxy's.

    `kguardian` isn't run by the operator: it is kguardian's own `/mcp`, on its llm-bridge in `observability`, without authentication (`ai.mcp.auth.allowUnauthenticated`). Its policy, `observability/kguardian-llm-bridge`, admits only the proxy and kguardian's web UI on port 8080, and lets it reach only CoreDNS, kguardian's broker and the proxy.

    `homepage` isn't run by the operator either: it is the dashboard's own `/api/mcp`, in `default`, on port 3000. It has no policy, but it requires a bearer token, `MCP_TOKEN` in the `homepage` 1Password item. Homepage reads it through `homepage-secret` and the proxy through `homepage-mcp-secret`, which holds only that field. Homepage refuses a request whose `Host` it doesn't know, so `HOMEPAGE_ALLOWED_HOSTS` lists the Service name with its port, exactly as in the server's `url`.

    The proxy reaches them through its own rule for port 3000, `kguardian` through one for port 8080 and `homepage` through one for its pod. `unifi_network` also requires a bearer token of its own (`UNIFI_NETWORK_MCP_HTTP_AUTH_TOKEN`), which the proxy sends.
- **`unifi-network-mcp-secret`** comes from the 1Password item `unifi-network-mcp`, every field prefixed with `UNIFI_NETWORK_`, the server's own variable names:

    | Field | Secret key | For |
    | --- | --- | --- |
    | `API_KEY` | `UNIFI_NETWORK_API_KEY` | Not used: the manifest sets the variable empty |
    | `MCP_HTTP_AUTH_TOKEN` | `UNIFI_NETWORK_MCP_HTTP_AUTH_TOKEN` | The server's own bearer token; at least 32 characters (`openssl rand -hex 32`) |
    | `USERNAME` | `UNIFI_NETWORK_USERNAME` | A local account on the gateway with the view-only role |
    | `PASSWORD` | `UNIFI_NETWORK_PASSWORD` | Its password |

    The server signs in with the login only. The account is view-only, so the gateway refuses writes whatever the server allows. Listing the Network application's backups needs Full Admin, so that tool fails.

    **`UNIFI_NETWORK_API_KEY` is empty on purpose.** With a key, a failed session login makes the server fall back to the key and stay there until its pod restarts: events, traffic flows and every write fail with `UniFiAuthError`. Without one, it tries the login again after a cool-down. The DPI application and category lists and the firewall policy ordering need a key, so those tools don't work.

- **`home-assistant-mcp-secret`** comes from the 1Password item `home-assistant-mcp`, every field prefixed with `HOMEASSISTANT_`: its field `TOKEN` becomes `HOMEASSISTANT_TOKEN`, a long-lived access token of a Home Assistant user of its own. That user's rights are the server's: an administrator can change the configuration, an ordinary user only control devices. `HOMEASSISTANT_URL` is the plain-HTTP address the gateway's `home-assistant` Backend also uses.
- **The servers that run Python tools don't check for updates**: `FASTMCP_CHECK_FOR_UPDATES=off` on `kubectl` and both Home Assistant servers, and `HA_MCP_DISABLE_UPDATE_CHECK` on both Home Assistant servers. Their policies would drop the call to PyPI. `HA_MCP_DISABLE_SETTINGS_UI` turns off ha-mcp's web settings page, so its configuration stays in Git.
- **`kubesearch`'s reference repositories** (`KUBESEARCH_POOL_REPOS`) are cloned into an `emptyDir` on start, with kubesearch.dev's databases (about 45 MB). A restart downloads them again.

Operating it:

```bash
kubectl -n ai get litellmproxy,litellmmodel            # Ready, and the model count
kubectl -n ai get litellmmcpserver,litellmteam,litellmvirtualkey
kubectl -n ai logs deploy/litellm
curl -s -H "Authorization: Bearer $KEY" https://litellm.cluster.vwn.io/v1/models
```

- **Admin UI:** `https://litellm.${DOMAIN_CLUSTER}/ui`, through Pocket ID.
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

### Hermes

How Hermes is wired to LiteLLM and how its profiles are set up is on the [AI](ai.md#hermes) page; these are the gotchas.

- **Sign-in.** One confidential Pocket ID client, `hermes`, serves both addresses, restricted to the admin group: everyone it admits gets the whole agent, shell included. Callback URLs: `https://hermes.${DOMAIN_CLUSTER}/auth/callback`, `https://hermes.${DOMAIN_CLUSTER}/api/auth/oidc/callback` and `https://hermes-admin.${DOMAIN_CLUSTER}/auth/callback`. Its ID and secret are `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the 1Password item `hermes`, which `hermes-secret` hands to the pod as `HERMES_DASHBOARD_OIDC_CLIENT_ID` and `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`. Create the client and the item before the first deploy: without them the pod never starts.
- **It runs as UID and GID 10000, not as root**, except for the `data-owner` init container below. That is the image's own `hermes` user, with `/opt/data` as its home: the only UID in its `/etc/passwd`, so any other leaves the shell without a user name or home. The image itself starts as root, so its startup hook can remap the user (`HERMES_UID`) and chown the volume before s6 drops each service to `hermes`. Started as 10000, that hook can't, so `HERMES_UID` does nothing and the `setup` init container runs the config migration instead. The kopiur mover uses the same UID and GID (`KOPIUR_MOVER_UID`, `KOPIUR_MOVER_GID`), so restored files keep their owner.
- **`data-owner` gives the volume's root to UID 10000.** A new volume's root belongs to `root`, and `fsGroup` sets only its group. The gateway doesn't mind, but any other Hermes process (**Run now** in the dashboard, `hermes cron run`) then refuses to connect to it (`unsafe_control_path`) and fails after 5 minutes with `Gateway starting: deadline`. The init container runs as root with only the `CHOWN` capability and changes nothing but `/opt/data` itself.
- **s6 needs `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES`** to start on the `/run` emptyDir.
- **`setup.sh` writes `${LITELLM_API_KEY}` into the profiles literally**, for Hermes to expand, so its ConfigMap (`hermes-scripts`) has Flux's substitution off. The overlay's ConfigMap keeps it, for `${DOMAIN_ID}` and `${DOMAIN_CLUSTER}`.
- **The key is readable from the shell.** The default profile reads it from the pod's environment (`LITELLM_API_KEY`); the terminal only gets the variables in `terminal.env_passthrough` (none), but the named profiles read the key as a file, and the shell runs as the same user, so it can read that.
- **The probes read the gateway's cron heartbeat** (`/opt/data/cron/ticker_heartbeat`, written every 60 seconds) rather than a port, so a stalled scheduler restarts the pod.
- **The image has older date tags** (`v2026.9.24`) that sort above the `v0.x` releases, so Renovate is kept on `v0.x`, and holds each release for three days.
- **An upgrade migrates its databases.** Rolling back the image doesn't undo that; restore the kopiur snapshot of the `hermes` volume (`just k8s kopiur snapshots ai`) instead, and check the last one is recent before merging an update.
- **`hermes-egress`** allows only:

    | Destination | Port | Why |
    | --- | --- | --- |
    | CoreDNS | 53 | Name lookups, through Cilium's DNS proxy for the names below |
    | The LiteLLM proxy | 4000 | Models and MCP servers |
    | `signal-cli` | 8080 | [Signal](#signal-cli) messages, through the daemon's JSON-RPC API and event stream |
    | `envoy-external` pods | 10443 | Pocket ID: discovery, tokens and keys for the sign-in |
    | `models.dev` | 443 | Model metadata, fetched at start and in the background, with no off switch |
    | `hermes-agent.nousresearch.com`, `nousresearch.github.io` | 443 | Hermes' published plugin catalog and skill hub index, read-only JSON. The catalog's address redirects to GitHub Pages, so it only loads with both. It also lists the plugins Nous has withdrawn, which Hermes then refuses; several code paths fetch it whatever the lazy-install switches say |
    | `github.com`, `api.github.com`, `*.githubusercontent.com`, `mise-versions.jdx.dev`, `tuf-repo-cdn.sigstore.dev` | 443 | mise: release downloads, version lists, and Sigstore's trust root to verify GitHub's attestations (without it an install hangs) |

    The names on 443 are checked twice: `toFQDNs` opens the addresses they resolve to, and `serverNames` lets a connection to those addresses through only when its TLS handshake asks for one of the same names. The second check matters because Cloudflare and GitHub Pages serve many unrelated sites from one address: without it, any site that shares an address with `models.dev` or the catalogs would be reachable. The two lists must match; a name only in `toFQDNs` is refused at the TLS handshake.

    So skill hub installs, `pip` and direct web fetches fail; web search goes through `kagi`. Hermes has no GitHub token; one an injection brings could push data to GitHub, which was accepted for mise. Its self-update check is off (`MISE_DISABLE_UPDATE_WARNING`).

- **Fetches Hermes makes on its own are off**, or each would fire `CiliumEgressPolicyDenied`: the model catalog (`model_catalog.enabled: false`), the model lists of OpenRouter and the Nous Portal, which the model picker downloads to see which models can reason (`model_catalog.excluded_providers`, which also hides them from the picker; the picker's other providers make no request, so they stay listed), the update check (`updates.check: false`), telemetry, and boto3's probe of the EC2 metadata address (`AWS_EC2_METADATA_DISABLED`). Lazy installs of tool dependencies and default plugins are off too (`HERMES_DISABLE_LAZY_INSTALLS` on both containers, `security.allow_lazy_installs: false` in the overlay), so Hermes reads its catalogs but installs nothing from them. Only installing a skill from the hub, or a plugin from the dashboard, still tries hosts outside the list; a drop from those is expected.
- **Two built-in toolsets are off** for every profile and platform (`agent.disabled_toolsets` in the overlay, which Hermes applies last, tool by tool):
    - **`web`** (`web_search`, `web_extract`). With no backend configured they fall back to the anonymous free tiers of Exa, Parallel, Firecrawl and Keenable, which `hermes-egress` drops: each call would wait 30 to 60 seconds for a timeout and fire `CiliumEgressPolicyDenied`. With the toolset off the model only sees `kagi`. `web.keyless_fallback` stays at its default: nothing calls it.
    - **`connections`**, Nous' hosted connectors (a Nous Portal feature we don't use). On, it logs `Connector search failed (D32)` whenever the model searches for one.
- **Restart Hermes after an MCP server restarts.** LiteLLM keeps using the server session it opened before, and every Hermes call to that server fails with `Session not found` ([KB-017](../../operations/troubleshooting/kb/017-litellm-stale-mcp-session.md)).
- **Signal belongs to the `ops` profile** (`HERMES_SIGNAL_PROFILE`): one number belongs to one profile. `setup.sh` writes the settings into that profile's `.env`, not the pod's environment, where the default profile would pick Signal up too. They come from the `hermes-signal` Secret, built from three fields of the `hermes` 1Password item: `SIGNAL_ACCOUNT_NUMBER` (Hermes' number, `+31…`), `SIGNAL_OWNER_NUMBER` and `SIGNAL_OWNER_UUID` (the owner's). Until the number is there, `setup.sh` skips Signal. Removing the fields later leaves the settings in the profile's `.env`; delete them there.
- **The allowlist holds the owner's number and UUID** (`SIGNAL_ALLOWED_USERS`). Hermes checks one identifier per message: the number when Signal includes it, which it only does once the owner has shared it with Hermes' number, and the UUID otherwise. The UUID isn't shown in the Signal apps; a dropped message logs it (`Dropped a message from unrecognized signal user …` in `profiles/ops/logs/gateway.log`). Scheduled jobs report with `--deliver signal` to `SIGNAL_HOME_CHANNEL`, the owner's UUID, which works whatever the number's privacy settings are.

### signal-cli

The [signal-cli](https://github.com/AsamK/signal-cli) image (`ghcr.io/asamk/signal-cli`) as a daemon for Hermes' Signal adapter, with a number of its own. Hermes doesn't talk to Signal itself: it reads messages from the daemon's event stream and sends through its JSON-RPC API (`http://signal-cli.ai.svc.cluster.local:8080`). Only the daemon reaches Signal's servers, so the Hermes pod keeps no internet access for it. No route.

- **The daemon runs in multi-account mode** (`daemon --http`, no `--account`): it starts before a number is registered, registration goes through its API, and Hermes names the account in every call. One pod only (`Recreate`, the chart's default here): two daemons would fight over the same keys.
- **Its API has no authentication** and can send, read and register as the account, so the `signal-cli` policy admits only the Hermes pod and the kubelet's probes, and lets the daemon reach only `**.signal.org` (`**`, since the chat connection is `grpc.chat.signal.org`, two labels below `signal.org`).
- **That API is also a way out.** The shell in the Hermes pod can make the daemon send a message to any number as Hermes, so an injected instruction could send what Hermes read to a stranger's phone. Accepted with the rest of Hermes' risks ([Prompt injection](ai.md#prompt-injection)).
- **Its volume** (`/var/lib/signal-cli`, backed up by kopiur) **holds the account's keys.** Losing it means registering the number again, and contacts see a safety-number change.
- **Hermes has its own number.** Linking it as a device to a personal account would hand it every conversation on that account. Keep the number: a lapsed number can be registered by someone else.

Registering the number, from the Hermes pod (the only one the policy lets in), once both apps run:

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

Then add `SIGNAL_ACCOUNT_NUMBER`, `SIGNAL_OWNER_NUMBER` and `SIGNAL_OWNER_UUID` to the `hermes` item. Reloader restarts Hermes when `hermes-signal` changes, and `setup.sh` switches Signal on for `ops`.

## cert-manager

| App | Sign-in |
| --- | --- |
| [cert-manager](#cert-manager_1) | No UI |

### cert-manager

[cert-manager](https://cert-manager.io) and the two Let's Encrypt `ClusterIssuer`s every certificate in the cluster is issued from. Both solve the DNS-01 challenge through Cloudflare, so nothing has to be reachable from the internet. The certificates themselves live with their consumers; the gateways' wildcards are in [network](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/network/README.md#certificates). Manifests: [`kubernetes/apps/cert-manager`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/cert-manager), with both Kustomizations in [cert-manager/ks.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/cert-manager/cert-manager/ks.yaml):

| Kustomization | What it holds | Notes |
| --- | --- | --- |
| `cert-manager` | The chart and its alert rules | Installed by bootstrap before Flux; opts out of substitution |
| `cert-manager-issuers` | `letsencrypt-production`, `letsencrypt-staging` and the Cloudflare token they share | Needs substitution, so it can't share the chart's Kustomization |

- **Bootstrap installs the chart first** (`bootstrap/kubernetes/helmfile/apps.yaml`), reading the version from [ocirepository.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/cert-manager/cert-manager/app/ocirepository.yaml) and the values from [helmrelease.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/cert-manager/cert-manager/app/helmrelease.yaml). Flux then adopts that release. Bootstrap reads those files verbatim, which is why `cert-manager` opts out of `${VAR}` substitution (see [clusters](https://github.com/qnimbus/home-lab/blob/main/kubernetes/clusters/README.md)). `cert-manager-issuers` doesn't: its zones come from `cluster-settings`.
- **The issuers are a second Kustomization because they need `${VAR}` substitution and the chart's Kustomization opts out of it.** Neither depends on the other: bootstrap installs cert-manager, its CRDs and webhook included, before Flux starts.
- **`cert-manager-issuers` is Ready once `letsencrypt-production` has registered its ACME account.** A `ClusterIssuer` has no status Flux understands on its own, so `healthCheckExprs` reads its `Ready` condition. The staging issuer is left out of `healthChecks` on purpose: nothing issues from it day to day, and an outage of Let's Encrypt's staging endpoint shouldn't mark the Kustomization failed.
- **The Cloudflare token** is the `API_TOKEN` field of the 1Password item `cloudflare-tunnel`, which other apps read too (`grep -rl "key: cloudflare" kubernetes/apps`). Rotating it re-renders all of their Secrets. cert-manager reads the Secret on every challenge, so it needs no restart.
- **A new domain goes into `dnsZones` of both issuers** in [clusterissuer.yaml](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/cert-manager/cert-manager/issuers/clusterissuer.yaml), as its `${DOMAIN_*}` variable. A `Certificate` for a zone neither lists is never issued: its challenge finds no matching solver.
- **Propagation checks go to Cloudflare's DNS-over-HTTPS resolvers only** (`dns01RecursiveNameservers`, `dns01RecursiveNameserversOnly`). Before asking Let's Encrypt to validate, cert-manager looks for the challenge record itself. The cluster's and the LAN's resolvers don't reliably show that record, so the check bypasses both. Don't remove the two values: issuance can then stall waiting for a record that is already public.
- **Nothing needs a `dependsOn` on `cert-manager` for its CRDs:** bootstrap installs them. A chart that creates its own `Issuer` and `Certificate`s, as the CNPG Barman plugin's does, needs neither Kustomization. Depend on `cert-manager-issuers` only for a resource that must not be applied before a `ClusterIssuer` is Ready; nothing does today.
- **The CRDs are chart templates (`crds.enabled`), protected by the chart's default `crds.keep: true`**, which puts `helm.sh/resource-policy: keep` on each one. Don't set `crds.keep: false`: uninstalling the release would then delete every `Certificate` in the cluster. See [helm-crds](../../reference/conventions/helm-crds.md).
- **The webhook runs two replicas behind a PodDisruptionBudget.** It validates every cert-manager resource, Flux's dry-runs included, so a single replica on a draining node would fail every Kustomization that holds a `Certificate` until it came back.
- **`CertManagerCertExpirySoon` fires a week after a missed renewal, not at a fixed time before expiry.** It compares against each certificate's own renewal time (`status.renewalTime`, from its `renewBefore`), so certificates that renew 15 days early, like the CNPG Barman plugin's, don't fire before they are due. A certificate whose `renewBefore` is less than 7 days would expire before the alert fires.
- **`CertManagerAbsent` keys on `job="cert-manager"`.** The chart's ServiceMonitor takes the job name from the `app.kubernetes.io/name` label, which is `cert-manager` for the controller only (the webhook and cainjector report under their own names).

Operating it:

```bash
kubectl get clusterissuer                          # both should be Ready
kubectl get certificate,certificaterequest -A      # what is issued, and what is stuck
kubectl get order,challenge -A                     # an issuance in progress
kubectl logs -n cert-manager deploy/cert-manager   # the controller: ACME and DNS-01 errors
just k8s sync-hr cert-manager cert-manager
```

Try a new `Certificate` against `letsencrypt-staging` first. Its rate limits are far higher, and its certificates are not trusted by browsers.

## database

| App | Sign-in |
| --- | --- |
| pgAdmin | Pocket ID (OAuth2), `administrators` group only |

The operators, pgAdmin and how each app gets its own database are on [PostgreSQL → The database namespace](../../infrastructure/storage/postgres.md#the-database-namespace).

## external-secrets

| App | Sign-in |
| --- | --- |
| External Secrets Operator, 1Password Connect | No UI; Connect takes the store's API token |

The operator, Connect and the `onepassword` store are on [Secrets → The `external-secrets` namespace](../../infrastructure/architecture/secrets.md#the-external-secrets-namespace). How to write an `ExternalSecret` is in [ExternalSecret conventions](../../reference/conventions/external-secrets.md).

## rook-ceph

| App | Sign-in |
| --- | --- |
| Ceph dashboard | Own login (`admin`), password from the `rook-ceph` 1Password item |

The Ceph cluster, its upgrade order and the settings not to change are on [Rook-Ceph](../../infrastructure/storage/ceph.md).

## security

| App | Sign-in |
| --- | --- |
| [Pocket ID](#pocket-id) | Passkeys; it is the identity provider the other apps sign in through |

### Pocket ID

[Pocket ID](https://pocket-id.org) is the cluster's OIDC provider: users sign
in with passkeys only. It is public, on `envoy-external` at the apex of
`${DOMAIN_ID}` (`vanwetten.id`), because every device that logs in to an OIDC
app has to reach it. Manifests:
[`kubernetes/apps/security/pocket-id`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/security/pocket-id).

- **Everything it knows is in its SQLite databases**
  (`/app/data/pocket-id.db`, and `francis.db` beside it) on the `pocket-id`
  PVC, next to uploaded logos:
  users, passkeys, groups, OIDC clients and their secrets, and every setting
  made in its admin UI, SMTP included. None of it is in Git, so the
  [kopiur](../../infrastructure/storage/backups.md#kopiur)
  backup is the only copy.
- **Secrets** come from the 1Password item `pocket-id`: `ENCRYPTION_KEY`,
  which encrypts the signing keys and other secrets in the database, and
  `MAXMIND_LICENSE_KEY`, with which it downloads MaxMind's GeoLite2 City
  database to show where a sign-in came from. Only the license key is
  needed, no account ID.
- **A database is only usable with the `ENCRYPTION_KEY` it was written
  with.** A kopiur restore needs the key as it was at backup time, so rotate
  it only with `encryption-key-rotate` (below), never by changing the
  1Password item alone.
- **First admin:** on a fresh install, create it at `https://${DOMAIN_ID}/setup`
  straight away: until then, anyone who reaches that page can. The sign-in
  page only works for an account that already has a passkey.
- **`ICON_LIBRARY_URL`** points at the selfh.st icons on GitHub. The default,
  a jsDelivr mirror of the same repository, only serves icons it already has
  cached: the repository is over jsDelivr's 50 MB limit, so every other icon
  fails with a 403 or 429.
- **`TRUST_PROXY: "true"`**: without it Pocket ID logs and geolocates every
  sign-in as coming from the Envoy pod.
- **`TZ` is `${CLUSTER_TIMEZONE}`** because the "sign-in from a new device"
  email formats its time on the server. The admin UI renders times in the
  browser and isn't affected.
- **The `groups` claim is only sent when a client asks for the `groups`
  scope.** A client that restricts access by group must request it, or every
  user looks group-less.
- **It runs as UID 1000, not the image's 65532.** The image runs the binary
  directly and changes no owners, so the pod keeps the UID the files on the
  PVC were written with, and `fsGroup` makes the volume writable.
- **`/app/cache` is an `emptyDir`.** Pocket ID keeps what it can download or
  render again there: the GeoLite database and default profile pictures.
  The root filesystem is read-only, and without a writable cache Pocket ID
  can't store them. It needs no backup.

#### Mail

Sign-in notifications and one-time login codes go through
[`mail/smtp-relay`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/mail/smtp-relay)
on its ClusterIP. Set it in the admin UI under Application Configuration →
Email:

| Field | Value |
| --- | --- |
| SMTP Host | `smtp-relay.mail.svc.cluster.local` |
| SMTP Port | `25` |
| SMTP User, SMTP Password | empty |
| SMTP From | `noreply@notifications.vanwetten.id` |
| SMTP TLS Option | None |
| Skip Certificate Verification | off |

The relay takes in-cluster mail without credentials or TLS and forwards it to
Resend over STARTTLS. It rejects any envelope sender outside
`notifications.vanwetten.id`, so the From address must stay in that domain.

#### Egress policy

`pocket-id-egress`
([`ciliumnetworkpolicy.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/security/pocket-id/app/ciliumnetworkpolicy.yaml))
limits what Pocket ID can reach, because it is public and holds the key that
signs every app's tokens. See [Network policies](../../infrastructure/networking/network-policies.md).

| Destination | Port | For |
| --- | --- | --- |
| CoreDNS | 53 | Lookups, through Cilium's DNS proxy for the hostname rules |
| `mail/smtp-relay` pods | 2525 | Mail. The Service's port 25 is translated to the pod's 2525 before the policy sees it |
| `download.maxmind.com` | 443 | The GeoLite2 City download, refreshed every 14 days |
| MaxMind's download bucket on Cloudflare R2 | 443 | `download.maxmind.com` redirects the download here, to a presigned URL |
| `raw.githubusercontent.com` | 443 | The icon library (`ICON_LIBRARY_URL`): its index, and the logos picked from it |
| `c-mds.fidoalliance.org` | 443 | Names and icons of passkey providers (`FIDO_CMDS_URL`), fetched by a cron job |

- **`VERSION_CHECK_DISABLED: "true"`**: the admin UI's update check calls
  `api.github.com`, which the policy doesn't allow. Renovate does that job.
- **`mds.fidoalliance.org`** (`FIDO_MDS_URL`) is only fetched when
  Authenticator verification is set to anything but Not required. Allow it
  before changing that setting.
- **Blocked, unused:** LDAP sync, SCIM, backchannel logout and federated
  client JWKS. Turning one on needs a rule first.
- **Setting a client logo by URL is blocked** and fires
  `CiliumEgressPolicyDenied`, unless the URL is on the icon library's host.
  Upload the image, or pick it from the icon library.

#### Operating

```bash
just k8s browse-pvc security pocket-id
kubectl exec -n security deploy/pocket-id -- /app/pocket-id one-time-access-token <username or email>
kubectl exec -n security deploy/pocket-id -- /app/pocket-id encryption-key-rotate --new-key <new key> --yes
```

- **`one-time-access-token`** prints a single-use sign-in link, for a lost
  passkey or a new device that has none yet. Add a passkey in the account's
  settings after signing in with it.
- **Rotating `ENCRYPTION_KEY`:** run `encryption-key-rotate` in the pod, then
  put the new key in the `pocket-id` 1Password item straight away and run
  `just k8s sync-es security pocket-id`. Reloader restarts the pod once the
  Secret changes.

## system

| App | Sign-in |
| --- | --- |
| Kopia UI (`kopiur`) | Own login, from the `kopiur` 1Password item |
| All other apps | No UI |

These apps provide what other apps rely on: storage drivers, backups, snapshots, autoscaling, config reloads, GPU access and the schema site. Manifests: [`kubernetes/apps/system`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system).

For the storage drivers and StorageClasses, see [Storage](../../infrastructure/storage/index.md). For kopiur, its repository and the Kopia UI, see [Backups](../../infrastructure/storage/backups.md#kopiur).

### crd-schema-publisher

It publishes a JSON schema for every CRD in the cluster and for the built-in Kubernetes resources. The schemas are served at `schemas.clustrs.dev` from a Cloudflare Pages project named `schemas`.

Manifests point at these schemas in their `yaml-language-server` line. See [YAML schema comments](../../reference/conventions/yaml-schemas.md).

### KEDA

`keda` does the scaling. `keda-add-ons-http` adds scaling on HTTP requests, which only the `http-scaler` component uses. To set up an app, see the [`keda` components](components.md#keda).

**If an app with the HTTP scaler returns a 500,** its namespace is probably missing from the add-on's [`ReferenceGrant`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/keda/app-http-add-on/referencegrant.yaml). Check the app's route:

```bash
kubectl -n <namespace> describe httproute <route>
```

If `ResolvedRefs` is `False` with reason `RefNotPermitted`, add the namespace to the `ReferenceGrant`. The route still shows as `Accepted`, so check `ResolvedRefs`.

The KEDA Grafana dashboard sets `allowCrossNamespaceImport: true` because Grafana runs in `observability`. Without it, the dashboard does not appear.

### Intel GPU resource driver

The driver makes each node's Intel GPU available to pods. To give an app a GPU, use the [`gpu` component](components.md#gpu).

The HelmRelease changes these chart settings:

- **CDI paths: `/var/cdi/static` and `/var/cdi/dynamic`.** `/etc` is read-only on Talos, so the driver crash-loops with the chart's defaults. The paths must match `cdi_spec_dirs` in [`cluster.yaml.j2`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/cluster.yaml.j2).
- **`manageBinding`: off.** Workloads only get a GPU bound to the `i915` or `xe` driver, and the GPU is not passed to virtual machines (VFIO).
- **`healthMonitoring`: off.** It needs xpumd, which the chart leaves off by default.
- **`privileged`: on.** The plugin reads GPU details from the device itself.

### Reloader

Reloader restarts a workload when its Secrets or ConfigMaps change. It works in every namespace. To turn this on for a workload, add the annotation `reloader.stakater.com/auto: "true"`.

### CRDs stay on uninstall

If you delete, rename or move the HelmRelease of `keda`, `keda-add-ons-http` or `snapshot-controller`, its CRDs stay. So do the objects of those kinds.

Each release marks its CRDs with `helm.sh/resource-policy: keep`. `keda` does this with the chart value `crds.additionalAnnotations`. The other two charts have no such value, so a post-renderer adds the annotation. See [Helm CRDs](../../reference/conventions/helm-crds.md) for the rule and what it costs.

Bootstrap installs the `snapshot-controller` CRDs before Flux starts, so an app that creates a `VolumeSnapshot` needs no `dependsOn`.

## vpn

| App | Sign-in |
| --- | --- |
| [qBittorrent](#qbittorrent) | Own login |
| [slskd](#slskd) | Own login, from the `slskd` 1Password item |
| airvpn, [port-check](#port-check) | No UI |

qBittorrent and slskd reach the internet only through AirVPN. Each one runs its own tunnel, in a gluetun container next to the app. To add an app, see the [`gluetun` component](components.md#gluetun). Manifests: [`kubernetes/apps/vpn`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn).

### How traffic stays in the tunnel

Two things stop an app from reaching the internet outside the tunnel:

- **gluetun's firewall** drops traffic that does not use the tunnel.
- **The app's `<app>-egress` network policy** lets the pod connect only to the AirVPN servers. It still works if gluetun is configured wrongly.

Their pods look up names through gluetun, never through the cluster's DNS server (CoreDNS).

gluetun needs `NET_ADMIN`, so the namespace is `privileged` for Pod Security. Only gluetun runs as root with added capabilities. The other containers in these pods run as non-root, without capabilities.

### slskd

AirVPN forwards one port to slskd, set in the `FORWARDED_PORT` field. Other Soulseek users connect to slskd on that port. You don't open a port on your router.

slskd uses these folders on the NAS:

- It shares `soulsync` and `music`, both read-only.
- It downloads to `downloads/slskd`. [SoulSync](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/downloads/README.md) reads the finished files there.

slskd scans its shared folders every hour. To share a new file at once, select **Rescan Shares** under System → Shares. Uploads are limited to 12000 KiB/s (about 100 Mbit/s).

The `slskd` 1Password item holds the four [gluetun fields](components.md#gluetun) and these:

| Field | Value |
| --- | --- |
| `USERNAME` | Login of the web UI |
| `PASSWORD` | Password of the web UI |
| `API_KEY` | 16 to 255 random characters, for SoulSync |
| `SOULSEEK_USERNAME` | Soulseek account. A name that nobody has taken is registered on connect |
| `SOULSEEK_PASSWORD` | Password of the Soulseek account |

### qBittorrent

qBittorrent has its own AirVPN device and forwarded port. Both are set in the `qbittorrent` 1Password item, which holds only the four [gluetun fields](components.md#gluetun). qBittorrent listens on the forwarded port and uses only the tunnel interface, `tun0`.

Downloads go to `downloads/torrents` on the NAS. qBittorrent and SoulSync see this folder at the same path.

**Settings.** A new volume gets its settings from [`qBittorrent.conf`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/vpn/qbittorrent/app/resources/qBittorrent.conf). After that, change settings in the web UI, because later changes to the file do not reach the volume.

The file is there so that you always have to sign in. The image's default skips the login for every private address. Requests through the gateway come from a private address, so they would need no password.

**First login.** Sign in as `admin` with the temporary password from the log:

```bash
kubectl -n vpn logs deploy/qbittorrent -c app
```

Then set your own password under Options → WebUI. Otherwise the password changes at every restart.

#### Torrent searches through the tunnel

Prowlarr can search torrent sites through qBittorrent's tunnel. gluetun serves an HTTP proxy on port 8888 for this. The proxy has no login, so only Prowlarr and the [port check](#port-check) may reach it.

1. In Prowlarr, open Settings → Indexers → Indexer Proxies.
2. Add an **HTTP** proxy with host `qbittorrent.vpn.svc.cluster.local`, port `8888` and tag `vpn`.
3. Give every torrent indexer the tag `vpn`. Leave Usenet indexers without it.

!!! warning

    A torrent indexer without the `vpn` tag is searched from your own address. Prowlarr does not warn you.

The proxy works only while qBittorrent's pod runs. slskd's gluetun runs the same proxy, for the port check only.

### Port check

A pod stays healthy when its forwarded port is closed or slskd loses its Soulseek login. Two CronJobs therefore check every 15 minutes, one for each app:

- Each asks [ifconfig.co](https://ifconfig.co) whether the app's forwarded port answers.
- `port-check-slskd` also asks slskd whether it is logged in.

!!! warning

    The request must go through the app's tunnel, by way of gluetun's HTTP proxy. A request from your own address lets your provider link that address to the one that torrent and Soulseek peers see.

The `VpnPortCheckFailing` alert fires when a check has not passed for an hour. It also fires while the NAS is down, because both apps then run no pods.

A failed Job is removed after 10 minutes. This stops `KubeJobFailed` from reporting it a second time. To find the reason, read the Job's log in VictoriaLogs, or run the check again:

```bash
kubectl -n vpn create job --from=cronjob/port-check-slskd port-check-manual
kubectl -n vpn logs -f job/port-check-manual
kubectl -n vpn delete job port-check-manual
```

### Operating

#### A pod stays in `Init`

The tunnel is probably not up, because the app starts only after gluetun's health check passes. Read gluetun's log:

```bash
kubectl -n vpn logs deploy/<app> -c gluetun
```

#### Change the AirVPN servers

1. Change `SERVER_NAMES`, `SERVER_1_IP` and `SERVER_2_IP` in the `airvpn` 1Password item.
2. Sync the new addresses: `just k8s sync-es vpn airvpn-servers`
3. For `qbittorrent` and for `slskd`, run:

    ```bash
    just k8s sync-es vpn <app>-vpn
    just k8s sync-ks vpn <app>
    ```

#### Change one app's VPN fields

Run `just k8s sync-es vpn <app>-vpn`. Reloader then restarts the app.

#### Test the tunnel

**Check the exit address.** It must differ from the address of your own connection:

```bash
kubectl -n vpn exec deploy/slskd -c gluetun -- wget -qO- https://ipinfo.io/ip
```

**Test the kill switch.** Take the tunnel down, then make a request. The request must fail. The last command restarts the pod, which brings the tunnel back:

```bash
kubectl -n vpn exec deploy/slskd -c gluetun -- ip link set tun0 down
kubectl -n vpn exec deploy/slskd -c app -- wget -qO- -T 10 https://ipinfo.io/ip
kubectl -n vpn rollout restart deploy/slskd
```
