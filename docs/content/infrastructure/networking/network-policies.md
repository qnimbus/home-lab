---
description: Which pods have a Cilium network policy, why, which still need one, and how to write and test one
---

# Network Policies

The cluster has no default-deny, and most apps have no policy. A pod gets an **egress allowlist** when it falls in one of the first three classes, and an **ingress** policy in the fourth:

| Class                    | Means                                                                                                                                                   |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Credentials**          | It holds credentials to an outside account that cost money or reach beyond the app: a paid API key, a GitHub App key, a Cloudflare, Tailscale or UniFi token, 1Password, the backup repository |
| **LLM**                  | It runs an LLM agent, serves one tools, or acts on what a model returns                                                                                   |
| **Internet**             | It is reachable from the internet: an HTTPRoute on `envoy-external`                                                                                       |
| **Gateway login**        | Ingress only. It sits behind the [`gateway-oidc`](../../platforms/kubernetes/components.md#gateway-oidc) login, so an `<app>-ingress` policy admits only the gateway, the kubelet's probes and the apps that call it, and nothing reaches it without signing in |

A policy also limits **ingress** only where a server without authentication of its own sits behind one that has it, as the MCP servers do behind LiteLLM: then only that front may connect.

The goal is per pod, not cluster-wide. A default-deny would stop a compromised pod from moving to other services, but only with every pod covered, and in a single-user cluster of trusted workloads that isn't worth its cost. An egress allowlist protects the pod it selects, whatever the rest of the cluster does: a compromised image or a misled agent can't send its credentials out or fetch more code. The classes are the pods where that matters: the ones holding what is worth stealing, the ones acting on text they don't control, and the ones anyone can reach.

The rule itself is in [`CLAUDE.md`](https://github.com/qnimbus/home-lab/blob/main/CLAUDE.md), under "Network policies".

## Policies

| Policy                   | Selects                          | Limits         | Allows                                                                                       | Class       |
| ------------------------ | -------------------------------- | -------------- | -------------------------------------------------------------------------------------------- | ----------- |
| `actions-runner-system/workflow-dispatch-egress` | the `workflow-dispatch` CronJobs | egress | CoreDNS, `api.github.com` | Credentials |
| `ai/alertmanager-mcp`    | the `alertmanager` MCP server    | both           | In: the LiteLLM proxy. Out: CoreDNS, Alertmanager, `GET` on `/api/v2/` only                  | LLM         |
| `ai/flux-mcp`            | the `flux` MCP server            | both           | In: the LiteLLM proxy. Out: the Kubernetes API                                               | LLM         |
| `ai/flux-operate-mcp`    | the `flux_operate` MCP server    | both           | In: the LiteLLM proxy. Out: the Kubernetes API                                               | LLM         |
| `ai/hermes-egress`       | Hermes                           | egress         | CoreDNS, the LiteLLM proxy, `signal-cli`, the `envoy-external` pods (Pocket ID), `models.dev`, Hermes' catalogs, and GitHub, `mise-versions.jdx.dev` and Sigstore's trust root for mise | LLM         |
| `ai/home-assistant-mcp`  | the `home_assistant` MCP server  | both           | In: the LiteLLM proxy. Out: Home Assistant's port 8123                                       | LLM, Credentials |
| `ai/home-assistant-read-mcp` | the `home_assistant_read` MCP server | both   | In: the LiteLLM proxy. Out: Home Assistant's port 8123                                       | LLM, Credentials |
| `ai/kubectl-mcp`         | the `kubectl` MCP server         | both           | In: the LiteLLM proxy. Out: the Kubernetes API                                               | LLM         |
| `ai/kubesearch-mcp`      | the `kubesearch` MCP server      | both           | In: the LiteLLM proxy. Out: CoreDNS, GitHub                                                  | LLM         |
| `ai/litellm-egress`      | the LiteLLM proxy                | egress         | CoreDNS, its Postgres, its Dragonfly, Traefik on the NAS, the model providers, `mcp.context7.com` and `mcp.kagi.com` by name, the MCP server pods, kguardian's llm-bridge, Homepage, the `envoy-external` pods (Pocket ID) | Credentials |
| `ai/signal-cli`          | the Signal daemon Hermes chats through | both     | In: Hermes, the kubelet's probes. Out: CoreDNS, `**.signal.org`                              | LLM, Credentials |
| `ai/unifi-network-mcp`   | the `unifi_network` MCP server   | both           | In: the LiteLLM proxy. Out: CoreDNS, the UniFi gateway                                       | LLM, Credentials |
| `default/paperless-dedupe` | paperless-dedupe, which holds a Paperless API token and the text of every document | both | In: `envoy-internal`, which signs users in through Pocket ID, and the kubelet's probes. Out: CoreDNS, paperless, LiteLLM | LLM, Credentials, Gateway login |
| `default/paperless-egress` | paperless, with its Gotenberg and Tika sidecars | egress | CoreDNS, its Postgres, its Dragonfly, the LiteLLM proxy, the `envoy-external` pods (Pocket ID), `raw.githubusercontent.com` (the Dutch OCR model, at startup), `imap.gmail.com` on 993 (mail fetching). Not `api.github.com`: the update check is off | LLM |
| `downloads/lidarr-ingress` | Lidarr | ingress | `envoy-internal`, which signs users in through Pocket ID except on `/api` and `/feed`, Prowlarr, the kubelet's probes, and ICMP destination unreachable | Gateway login |
| `downloads/prowlarr-ingress` | Prowlarr | ingress | `envoy-internal`, which signs users in through Pocket ID except on `/api`, Sonarr, Radarr, Lidarr, SoulSync, the kubelet's probes, and ICMP destination unreachable | Gateway login |
| `downloads/radarr-ingress` | Radarr | ingress | `envoy-internal`, which signs users in through Pocket ID except on `/api` and `/feed`, Configarr, Prowlarr, Seerr, the kubelet's probes, and ICMP destination unreachable | Gateway login |
| `downloads/sabnzbd-ingress` | Sabnzbd | ingress | `envoy-internal`, which signs users in through Pocket ID except on `/api`, Sonarr, Radarr, Lidarr, SoulSync, the kubelet's probes, and ICMP destination unreachable | Gateway login |
| `downloads/sonarr-ingress` | Sonarr | ingress | `envoy-internal`, which signs users in through Pocket ID except on `/api` and `/feed`, Configarr, Prowlarr, Seerr, the kubelet's probes, and ICMP destination unreachable | Gateway login |
| `observability/goldilocks-dashboard-ingress` | Goldilocks' dashboard | ingress | `envoy-internal`, which signs users in through Pocket ID, and the kubelet's probes | Gateway login |
| `observability/kguardian-broker-ingress` | kguardian's broker, which holds everything it recorded | ingress | kguardian's web UI and llm-bridge, and its controllers, which run on the host network (`host`, `remote-node`, `kube-apiserver`), and ICMP destination unreachable | LLM |
| `observability/kguardian-frontend-ingress` | kguardian's web UI | ingress | `envoy-internal`, which signs users in through Pocket ID, and the kubelet's probes | Gateway login |
| `observability/kguardian-llm-bridge` | kguardian's AI assistant and `kguardian` MCP server | both | In: the LiteLLM proxy, kguardian's web UI. Out: CoreDNS, kguardian's broker, the LiteLLM proxy | LLM |
| `security/pocket-id-egress` | Pocket ID                     | egress         | CoreDNS, the SMTP relay, MaxMind's download host and its R2 bucket, `raw.githubusercontent.com`, `c-mds.fidoalliance.org` | Internet, Credentials |
| `vpn/qbittorrent-egress` | qBittorrent and its gluetun sidecar | egress | The two AirVPN servers on UDP 1637, and ICMP destination unreachable to them. No DNS: names are resolved through the tunnel | Credentials |
| `vpn/qbittorrent-ingress` | qBittorrent | ingress | `envoy-internal`, SoulSync and the kubelet's probes on the web UI; Prowlarr on gluetun's HTTP proxy; the port check on the same proxy | Credentials |
| `vpn/slskd-egress` | slskd and its gluetun sidecar | egress | The two AirVPN servers on UDP 1637, and ICMP destination unreachable to them. No DNS: names are resolved through the tunnel | Credentials |
| `vpn/slskd-ingress` | slskd | ingress | `envoy-internal`, SoulSync and the kubelet's probes; the port check on the API and gluetun's HTTP proxy | Credentials |

Why each rule is there:

- **`ai`:** the [AI](../../platforms/kubernetes/ai.md) page and [App Notes → ai](../../platforms/kubernetes/app-notes.md#ai).
- **`security/pocket-id-egress`:** [App Notes → Pocket ID](../../platforms/kubernetes/app-notes.md#pocket-id).
- **The Gateway login policies** (`downloads`, Goldilocks, kguardian's web UI): [Gateway login → What it doesn't cover](../../reference/conventions/gateway-login.md#what-it-doesnt-cover).
- **kguardian's broker and llm-bridge:** [`observability/README.md`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md), until the namespace moves to this site.
- **`workflow-dispatch-egress`:** [`actions-runner-system/README.md`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/actions-runner-system/README.md), likewise.
- **`default/paperless-dedupe` and `default/paperless-egress`:** their rows above.

**One more policy exists that nobody wrote:** `rook-ceph/rook-ceph.rbd.csi.ceph.com-ctrlplugin`, which the ceph-csi-operator creates and recreates when deleted. It denies all ingress to the RBD controller plugin, which listens on no port. See [Rook-Ceph](../storage/ceph.md#dont-change). Every other operator's or chart's own policy is switched off or deleted: they don't appear in Git and drop traffic nobody planned for.

## Not covered yet

Pods in a class that have no policy, roughly in the order to do them. Each gets its own change.

| Pod                                                    | Class                 | Notes                                                                                                   |
| ------------------------------------------------------ | --------------------- | ------------------------------------------------------------------------------------------------------- |
| `flux-system/konflate`                                 | Credentials, Internet | Its own GitHub App key (checks and PR comments only). Pulls charts and images from many registries, so "public addresses on 443, not the LAN or the cluster" is the practical allowlist |
| `external-secrets/onepassword-connect`                 | Credentials           | Reads every item in the `homelab` vault                                                                 |
| `default/paperless-gpt`                                | LLM                   | Acts on what the NAS models return                                                                      |
| `flux-system/flux-receiver` (notification-controller)  | Internet, Credentials | GitHub token                                                                                            |
| `flux-system/source-controller`                        | Credentials           | The GitHub App key Flux reads the repository with                                                       |
| `observability/kromgo`                                 | Internet              | Only needs Prometheus                                                                                   |
| `default/whoami`                                       | Internet              | Needs nothing                                                                                           |
| `mail/smtp-relay`                                      | Credentials           | Resend keys: sends as our domains                                                                       |
| `default/mail-archiver`                                | Credentials           | The archived mail accounts' credentials, kept in its database                                           |
| `system/kopiur`                                        | Credentials           | Every backup's repository password                                                                      |
| Each app's CNPG instances (`<app>-postgres`)           | Credentials           | The Garage S3 keys of the database backups, from the [postgres component](../storage/postgres.md)       |
| `actions-runner-system/actions-runner-controller`      | Credentials           | GitHub App key; the runners it starts run CI jobs                                                        |
| `cert-manager`, `network/external-dns` (Cloudflare), `network/cloudflare-tunnel`, `system/crd-schema-publisher`, `default/homepage` | Credentials | Cloudflare tokens. `default/homepage` is in the LLM class too: it serves the `homepage` MCP server |
| `network/external-dns` (UniFi), `observability/unpoller`, `default/unifi-voucher-site` | Credentials | UniFi credentials                                                  |
| `network/tailscale-operator`                           | Credentials           | Tailscale OAuth client                                                                                  |
| `media/plex`                                           | Internet              | Reaches plex.tv, its relays and metadata providers, plus multicast discovery: the hardest to allowlist  |
| `automation/n8n`, `automation/waha`, `observability/alertmanager` | Credentials? | Not decided whether they belong in the class: n8n keeps its workflows' credentials, waha a WhatsApp session, Alertmanager a Pushover token |

A new app in a class gets its policy in the same change that adds it.

### Can't be covered

A pod on the host network is outside Cilium's policies, and Talos's firewall only filters what comes in, so nothing can limit what it sends. Each one here is an accepted exception, decided by the user:

| Pod                       | Class       | Notes |
| ------------------------- | ----------- | ----- |
| `kube-system/etcd-defrag` | Credentials | Talos's etcd certificate and key, which read and write all of etcd: a compromised image is cluster-admin. Accepted because the image is pinned by digest, Renovate never automerges it and labels its PRs `renovate/etcd-key`, and its author is SIG-etcd's tech lead. See [kube-system](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md) |

## Alerts

Hubble exports one metric, `hubble_drop_total`, labelled with both ends of each dropped flow (namespace and workload, and the destination's DNS name or IP). Two rules in [`cilium/app/prometheusrule.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/cilium/app/prometheusrule.yaml) fire on policy drops:

| Alert                       | Severity | Fires when                                                                                                         |
| --------------------------- | -------- | ------------------------------------------------------------------------------------------------------------------ |
| `CiliumEgressPolicyDenied`  | critical | A pod with an egress allowlist tried to reach something outside it: a missing rule, or the pod doing something it shouldn't |
| `CiliumIngressPolicyDenied` | warning  | A pod tried to connect to a server that admits only its listed clients: a missing client, or a pod going around the front the server sits behind |

Ingress is a warning: the server being protected is not the one misbehaving, and the drop has already protected it. The caller it names is the pod to look at.

**A request an HTTP rule refuses counts as a drop too, under another reason.** Cilium's Envoy answers it with `403 Access denied`, and Hubble counts it with `protocol="HTTP"` and `reason="DROP_REASON_UNKNOWN"`, not `POLICY_DENIED`. `CiliumEgressPolicyDenied` matches both, so a write `ai/alertmanager-mcp` tries fires it like any other blocked egress. It counts requests rather than packets, and names the destination pod, not the path.

**So does a TLS connection a `serverNames` rule refuses**, with `protocol="Unknown L7"` and the same reason; the alert matches that too. Its `destination` is the allowed name the address belongs to, not the name that was refused.

## Writing one

- **A `CiliumNetworkPolicy`** in a `ciliumnetworkpolicy.yaml` next to the pod's other manifests, in the folder's `kustomization.yaml`. Named `<app>-egress` when it limits egress only, `<app>-ingress` when it limits ingress only, `<app>` when it limits both directions.
- **Select on labels that survive a rollout:** `app.kubernetes.io/name` and `app.kubernetes.io/instance`, never `pod-template-hash`.
- **Egress, one rule per kind of destination:**
    - CoreDNS: `toEndpoints` on `io.kubernetes.pod.namespace: kube-system`, `k8s-app: kube-dns`, port 53 `ANY`. A pod that only talks to the Kubernetes API by its Service address doesn't need it.
    - In the cluster: `toEndpoints` on the target's labels (add `io.kubernetes.pod.namespace` for another namespace), or `toEntities: [kube-apiserver]` on port 6443 for the API.
    - The LAN: `toCIDR` with the address. Mounts and scrape targets are on IPs anyway.
    - The internet: `toFQDNs` with `matchName`. This needs `rules: dns: [{matchPattern: "*"}]` on the CoreDNS entry, which sends the pod's lookups through Cilium's DNS proxy so it learns the addresses. CoreDNS runs without `autopath` for this (see [`kube-system`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/kube-system/README.md)).
- **A TLS name rule** (`serverNames` under the `toPorts` of a `toFQDNs` rule on 443, listing the same names) where the pod runs an agent. `toFQDNs` allows addresses, not names, and a CDN such as Cloudflare or GitHub Pages serves many sites from one address, so without it the pod reaches every site that shares an address with an allowed name. Cilium's Envoy then reads the name each TLS handshake asks for and resets the connection when it isn't listed; wildcards work as in `matchPattern`. `ai/hermes-egress` has one.
- **An HTTP method or path rule** (`rules: http: [{method: GET, path: ...}]` under `toPorts`) where the port alone would allow too much: a server without a login of its own that also takes writes, as `ai/alertmanager-mcp` reads Alertmanager. Cilium's Envoy then handles that port and answers a refused request with `403 Access denied`. Only for plain HTTP: it can't see inside TLS.
- **Ingress**, where it applies: `fromEndpoints` on the front's labels, on the server's port. Nothing else reaches the pod after that, Prometheus and `kubectl port-forward` included.
- **ICMP destination unreachable on ingress** (`icmps` with type 3, without a source) where a pod with an ingress policy calls Services that can be without pods. Cilium answers such a call with this message. Without the rule the policy drops the answer, so the app waits for a timeout and `CiliumIngressPolicyDenied` fires with no source. `downloads/prowlarr-ingress` has one, for when Lidarr is off.
- **Find out what the pod talks to first**, with `just k8s cilium flows <namespace> <app>` running while you use every feature of the app, and the app's docs for anything it does only now and then (update checks, telemetry, token refreshes). Turn off what it doesn't need rather than allowing it.

## Testing

The [`just k8s cilium`](../../reference/just-recipes.md#just-k8s-cilium) recipes wrap `hubble`, which comes with mise. Each passes `-P`, which port-forwards to `hubble-relay` in `kube-system` for that one command, so it sees the flows on every node. In audit mode, what the policy would drop is let through and shown as `AUDITED`.

**Start `flows` or `drops` before the test, not after.** They follow the stream: each node keeps only its last 4,095 flows, which on a busy node is about 20 seconds, so looking back afterwards usually finds nothing, drops included.

- **A server-side dry run proves nothing** about traffic. After the policy is live, send a real request through every rule: start `drops` for the namespace, then use the app.
- **Audit a new policy on the pod it goes live on.** Audit mode belongs to a pod, not to the app: a replaced pod takes it along, and its successor is enforced from its first packet. The commit that adds a policy usually replaces the pod too (a new env var, mount or init container does), so start `drops` for the namespace before the merge, and `audit` for the app once the new pod is `Running`. `drops` shows what the pod does while it starts (an init container's download, a migration), which is enforced already. Only when the commit leaves the pod as it is can `audit` start before the merge: it works on a pod no policy selects yet, and the pod stays in audit mode as the policy arrives. Then use every feature of the app, add a rule for each `AUDITED` line you want to keep, and press Ctrl-C.
- **Audit mode switches the policy off, and nothing alerts on it.** It is set on the pod's Cilium endpoint, not in Git, so Flux never resets it, and audited flows are not drops, so `CiliumEgressPolicyDenied` stays quiet. It only ends with the `audit` session, `enforce`, or the pod being replaced. After a session that didn't end with Ctrl-C, check `audited`.
- **Something is blocked that shouldn't be:** `drops` names both ends and the direction. An `EGRESS DENIED` line is a missing rule in the source pod's policy; an `INGRESS DENIED` one is a caller missing from the destination's. To unblock it while you work out the rule, run `audit` for the pod: traffic flows again, and every connection the policy would have dropped keeps appearing. For a hostname rule that stopped working, look for the pod's lookup in `flows`: no DNS rule (`rules: dns`) on the CoreDNS entry means Cilium never learned the address.
- **A hostname rule can work for a while and then not:** Cilium only allows the addresses it saw the name resolve to. Check again after the pod restarts.
- **The alerts are the long-term test.** A drop weeks later is usually a destination nobody knew about: add a rule, or turn the feature off.
