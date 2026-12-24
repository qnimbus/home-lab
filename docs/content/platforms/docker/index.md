---
description: Docker Compose stacks on the NAS, deployed by doco-cd
icon: material/docker
---

# Docker

Some services run outside Kubernetes, as Docker Compose stacks on the TrueNAS
host. Some have to keep working while the cluster is down or being rebuilt
(BGP, the reverse proxy and its DNS records). Others belong next to the NAS's
own hardware (the host and disk exporters, llama.cpp on its GPU).

## How stacks are deployed

[doco-cd](https://github.com/kimdre/doco-cd) runs on the NAS as the
[`99-doco-cd`](#99-doco-cd) stack and is configured by
[`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml):

- deploys on every push to `main` through a GitHub webhook (see
  [Webhook](#webhook)), and polls `qnimbus/home-lab` `main` every hour as a
  fallback, over HTTPS and without credentials (the repository is public)
- auto-discovers stacks one directory deep under `docker/nas/`
- deletes stacks whose directory disappears
- resolves `op://` secrets from 1Password and passes them to Compose as
  `${VAR}` (see [Secrets](../../infrastructure/architecture/secrets.md#nas-doco-cd))

Each stack is `docker/nas/NN-<app>/docker-compose.yaml`, with its image tags
inline for Renovate's `docker-compose` manager. The `NN-` prefix only sorts the
directory listing: doco-cd deploys every stack at the same time, and only a
`depends_on` in its config makes one wait for another.

!!! danger "Don't rename stack directories"

    doco-cd names each Compose project after its directory, overriding any
    top-level `name:`. Renaming or renumbering a stack directory makes it
    delete the old stack and create a new one. Named volumes carry the
    project name as a prefix (`02-traefik_acme`) unless they set an explicit
    `name:`, so the new project starts with new, empty volumes, and the old
    ones stay behind under the old prefix. Data on a dataset (an absolute
    host path) is unaffected. Keep directory names stable.

To deploy without waiting for the webhook or the poll, for example after a
failed deploy:

```sh
just docker sync-stacks     # poll main now through doco-cd's REST API
just docker containers      # every stack's containers, images and status
just docker logs            # the last log lines of every stack
```

`sync-stacks` calls `POST /v1/api/poll/run` on doco-cd's API
(`https://doco-cd.vwn.app`, through Traefik) with the key from 1Password
(`op://homelab/doco-cd/API_SECRET`), waits for the run, and fails if it
doesn't succeed. Only changed stacks are redeployed. doco-cd reads its keys
from the `api_keys` file (`API_KEYS_FILE`), where this key has the `write`
role: enough for every `just docker` recipe (listing, stopping, poll runs),
not for deleting projects. [Just recipes](../../reference/just-recipes.md#just-docker)
lists them all.

Changes to `docker/nas/.doco-cd.yaml` take effect on the next run: doco-cd
reads it from the repository every time.

### Webhook

GitHub sends push events for `qnimbus/home-lab` to
`https://doco-cd-webhook.vwn.app/v1/webhook`. The NAS is LAN-only, so the
request goes through the cluster: Cloudflare Tunnel → `envoy-external` → an
Envoy Gateway `Backend` in the `network` namespace that points at doco-cd's
Traefik route on the NAS (`doco-cd.vwn.app:443`, over TLS). The `HTTPRoute`
rewrites the Host header to that name, because Traefik routes on it, and
matches only `/v1/webhook`, as an exact path. See
[`kubernetes/apps/network/doco-cd-webhook/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/doco-cd-webhook).

!!! warning "Keep the match `Exact`"

    The same route serves `/v1/api`, where the `write` key can stop stacks and
    trigger deploys. A prefix match would put the API on the internet. This
    is the NAS's only public path.

doco-cd checks each request's HMAC-SHA256 signature against
`WEBHOOK_SECRET_FILE`. The GitHub webhook must use the same secret
(`op://homelab/doco-cd/WEBHOOK_SECRET`), with content type `application/json`
and only the push event.

GitHub sends push events for every branch, not just `main`. `.doco-cd.yaml`
sets `webhook_filter: ^refs/heads/main$` so doco-cd skips the others, and
`reference: refs/heads/main` so deploys always run from `main`. Without them,
pushing a PR branch (Renovate's included) would deploy it to the NAS before
it is merged.

The webhook only speeds a deploy up. When the cluster is down, doco-cd still
polls `main` every hour.

## Ingress and DNS

[Traefik](https://traefik.io) ([`02-traefik`](#02-traefik)) is the reverse
proxy for every stack on the shared `apps` network. It listens on
`10.10.2.100`, an address [FRR](#00-frr) announces to the UniFi gateway over
BGP, and terminates TLS for `*.vwn.app` with a Let's Encrypt wildcard
certificate (Cloudflare DNS-01). It also serves plain HTTP on 8080
(`web-alt`) for a router that doesn't name an entrypoint.

A stack opts in with labels:

```yaml
labels:
  dexd.enabled: "true"       # create a DNS record in UniFi
  traefik.enable: "true"
  traefik.http.routers.myapp.entrypoints: websecure
  traefik.http.routers.myapp.rule: Host(`myapp.vwn.app`)
  traefik.http.services.myapp.loadbalancer.server.port: "8080"
```

[dexd](https://github.com/ishioni/dexd) ([`01-dexd`](#01-dexd)) watches
Docker labels and writes a CNAME to the UniFi gateway for each `Host()` rule,
pointing at `docker.vwn.app`. That name is a `DNSEndpoint` for `10.10.2.100`
([`network/external-services`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/network/external-services)),
which external-dns-cloudflare excludes. NAS services are LAN-only: none of
their names reach public DNS. The zone each name goes in is in
[DNS naming](../../reference/conventions/dns-naming.md).

## Stacks

### `00-frr`

[FRR](https://frrouting.org) in host network mode. It peers with the UniFi
gateway (`10.10.0.1`, ASN 64513) as ASN 64515 from the NAS's LAN address
`10.10.0.41` (also its router ID), and announces Traefik's address
`10.10.2.100/32`.

`pbrd` adds one policy route on `br-apps`, the `apps` bridge: traffic from
Traefik's container (`172.16.8.2`) to `10.10.0.0/24` goes through the gateway
instead of straight across the LAN, so a LAN client's reply returns the way
its request came in. That is why Traefik has a fixed address on `apps` (see
[`bootstrap/docker`](https://github.com/qnimbus/home-lab/tree/main/bootstrap/docker#the-apps-network)).
The config is
[`config/frr.conf`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/00-frr/config/frr.conf).

### `01-dexd`

DNS records on the UniFi gateway for labelled containers, through the UniFi
API (`UNIFI_API_KEY`, from the shared `unifi` 1Password item). Each record
gets a TXT record with the `dkr.` prefix that marks it as dexd's.

### `02-traefik`

Reverse proxy and TLS termination for the other stacks. Its dashboard is at
`traefik.vwn.app`, LAN-only and without a login. It joins the `apps` network
as external: `just bootstrap nas` creates the network, so stacks can attach
to it before Traefik is deployed. The certificates are in the `acme` volume;
a new volume only means Traefik requests them again.

Its Cloudflare token comes from `op://homelab/doco-cd/CF_API_TOKEN`, as
`CF_API_TOKEN`, renamed to `CLOUDFLARE_DNS_API_TOKEN` in the compose file.

### `03-garage`

[Garage](https://garagehq.deuxfleurs.fr) as an S3-compatible object store,
one node, with [garage-ui](https://github.com/noooste/garage-ui) to manage
it. Its data is in the `Apps/garage` dataset ([NAS
Datasets](../../infrastructure/storage/nas.md)), mounted as `meta/` and
`data/`; both folders must exist, owned by `apps` (568), or the deploy fails.

| Address | Serves | Used by |
| --- | --- | --- |
| `http://10.200.0.41:3900` | S3, published only on the storage network | The cluster |
| `https://s3.vwn.app` | S3, through Traefik | Other S3 clients on the LAN |
| `https://garage.vwn.app` | garage-ui, through Traefik | Administrators |
| `http://garage:3903` | Admin API, only on the `apps` network | garage-ui |

The region is `garage`, and clients use path-style addresses
(`https://s3.vwn.app/<bucket>`): there is no `root_domain` for bucket
subdomains.

- **`--single-node`** gives the node its storage layout on first start, so
  there is no `garage layout assign`. Its capacity is the size of the dataset's
  pool. Garage refuses the flag once the layout has changed, so a later
  `garage layout` change means removing it from the compose file.
- **Buckets and keys are made by hand**, with the CLI in the container or in
  garage-ui. Every client gets its own key, allowed only on its own bucket:

    ```bash
    docker exec garage /garage bucket create <bucket>
    docker exec garage /garage key create <client>
    docker exec garage /garage bucket allow --read --write <bucket> --key <client>
    ```

    Keep the key's ID and secret in the 1Password item of the app that uses it.

    | Bucket | Key | Used by | 1Password |
    | --- | --- | --- | --- |
    | `cnpg` | `cnpg` | CNPG's base backups and WAL ([PostgreSQL](../../infrastructure/storage/postgres.md#backups)) | `cloudnative-pg`: `GARAGE_ACCESS_KEY`, `GARAGE_SECRET_KEY` |
- **The metadata is snapshotted every hour** into `meta/snapshots`
  (`metadata_auto_snapshot_interval`). A ZFS snapshot of a running Garage is
  crash-consistent; if its LMDB database won't open after a restore, Garage
  can start from one of those snapshots. The dataset goes to B2 every 2 hours
  ([off-site backups](../../infrastructure/storage/nas.md#off-site-backups)).
- **No server-side encryption.** Garage ignores the S3 `AES256` header, and
  only encrypts with a key the client sends with every request (SSE-C).
- **garage-ui signs in only through Pocket ID**, with the OIDC client
  `garage-ui` (callback `https://garage.vwn.app/auth/oidc/callback`). Only the
  Pocket ID group `administrators` gets in, checked twice: the client is
  restricted to it in Pocket ID, and garage-ui refuses a sign-in whose
  `groups` claim lacks `GARAGE_UI_AUTH_OIDC_ADMIN_ROLE`. Whoever gets in has
  full access. Don't add an `access_control` section: it replaces that check
  with per-team permissions, and lets in users who match no team. Its password
  and token logins are off. A restart signs everyone out, as its signing key
  isn't kept.
- **When the cluster is down**, garage-ui can't sign anyone in, but S3 keeps
  working, and so does `docker exec garage /garage ...`.

Its secrets are in the 1Password item `garage`: `RPC_SECRET`, `ADMIN_TOKEN`
(Garage's admin API, which garage-ui uses too), `OIDC_CLIENT_ID` and
`OIDC_CLIENT_SECRET`.

### `04-zot`

[Zot](https://zotregistry.dev) as a read-only pull-through cache for container
images. It fetches an image from its upstream registry on the first request,
passes it on while it downloads, and keeps it. The cluster's nodes ask Spegel
first, then zot, then the upstream registry, so they keep pulling when the NAS
is down. How that is set up is in
[`kubernetes/talos`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/README.md#registry-mirrors).

| Address | Used by |
| --- | --- |
| `http://10.200.0.41:5000`, only on the storage network | The nodes, and Prometheus (`/metrics`) |
| `https://registry.vwn.app`, through Traefik | The web UI, and other clients on the LAN |

Each upstream has its own path, so `ghcr.io/<image>` is
`registry.vwn.app/ghcr/<image>`:

| Upstream | Path |
| --- | --- |
| `docker.io` | `/docker-hub`, with `library/` for an official image |
| `ghcr.io` | `/ghcr` |
| `registry.k8s.io` | `/k8s` |
| `quay.io` | `/quay` |

- **No login, and nobody can push or delete.** Anyone on the LAN can browse
  the images and pull through it, so only public images belong here. It has no
  secrets.
- **An image is removed 90 days after its last pull** and fetched again when
  someone asks for it. An image pulled by digest is stored without its tag, so
  the web UI doesn't show the tag.
- **`compat: docker2s2` is needed** for images that still use Docker's own
  manifest format, among them Ceph's and most of `registry.k8s.io`. Without it
  zot refuses them with a 503.
- **`stream` can't be combined with `maxRetries`.** Without `stream`, zot
  downloads a whole image before it answers, and containerd gives up on it
  after 30 seconds.
- **`maxConcurrentStreams` is far above its default of 32.** It counts layers
  over all images together, and one image can have dozens. An image over the
  limit isn't streamed, with the same 30-second timeout as a result.
  `reqConcurrent` raises the 3 downloads at a time zot allows per upstream.
- **Its data is in the `Apps/zot` dataset**, which must exist, owned by `apps`
  (568), or the deploy fails. It has no snapshots and no off-site copy: the
  cache refills itself.
- **Zot doesn't repair damaged files**, for example after a power loss
  ([zot#4815](https://github.com/project-zot/zot/issues/4815)): the image keeps
  failing. Stop the container, empty `/mnt/tank/Apps/zot` and start it again.

### `09-exporters`

`node-exporter` (host network, port 9100) and `smartctl-exporter`
(privileged, port 9633) for the NAS's host and disk metrics, scraped by the
cluster's Prometheus through the `truenas-*` ScrapeConfigs in
[kube-prometheus-stack](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/kube-prometheus-stack/app/scrapeconfig-truenas.yaml).

### `10-llama`

Two [llama.cpp](https://github.com/ggml-org/llama.cpp) servers on the NAS's
Radeon 890M (Vulkan), each with an OpenAI-compatible API behind Traefik. The
cluster reaches them through LiteLLM (see [AI](../kubernetes/ai.md#nas)).

| Service           | Address                      | Presets                                                                |
| ----------------- | ---------------------------- | ---------------------------------------------------------------------- |
| `llama-server`    | `https://llama.vwn.app`      | `config/models.ini`: chat and OCR models, one loaded at a time         |
| `llama-embedding` | `https://embeddings.vwn.app` | `config/models.embedding.ini`: harrier-oss-v1-0.6b, last-token pooling |

The model files live on the NAS in `/mnt/tank/AI/models`, mounted read-only
at `/models`. They are not in Git: download a new one there before adding a
preset that points at it.

#### Always on, and on demand

- **`llama-embedding` always runs.** paperless embeds every new document and
  rebuilds its index nightly, so the endpoint has to be up. doco-cd starts it
  on every deploy, and `restart: unless-stopped` brings it back after a
  reboot.
- **`llama-server` is on demand.** It carries
  `cd.doco.deployment.autostart: "false"`: doco-cd creates its container but
  doesn't start it, and leaves it stopped when it redeploys. Start and stop
  it by hand:

    ```bash
    just docker llama-start
    just docker llama-stop
    just docker llama-status   # both containers
    ```

    If it was running, `restart: unless-stopped` brings it back after a NAS
    reboot; a stopped one stays stopped. While it is stopped, Traefik has no
    route for it: it only routes running containers.

#### Gotchas

- **They share the GPU and the system RAM** (the 890M has no memory of its
  own), and only about 32 GiB of the 42 GB Vulkan reports is usable.
  `--models-max 1` loads one model at a time, so paperless-gpt's OCR
  (`GLM-OCR`) and the model that suggests metadata unload each other. Don't
  raise it while `sleep-idle-seconds` is set: see
  [Unloading an idle model](llama-tuning.md#unloading-an-idle-model).
- **A model unloads after 30 minutes without a request**
  (`sleep-idle-seconds = 1800`), and the next request waits for it to load.
- **Switching between large models takes one to two minutes**, as the files are
  read from hard disks.
- **Thinking is a request parameter, not a preset**, so switching costs no
  reload. `Qwen3.6-35B-A3B` has `reasoning = off`, and a request with
  `"chat_template_kwargs": {"enable_thinking": true}` turns it on for that
  reply. LiteLLM's `nas/Qwen3.6-35B-A3B-Thinking` adds it, with the thinking
  sampling values (see [AI](../kubernetes/ai.md#nas)). Both modes share the
  instance's one slot, so a long thinking reply makes paperless wait.
- **`load-mode = none` is set for every chat preset** (in `[*]`). Never use
  `mmap`: loading a 35B model that way
  [can panic the kernel](llama-tuning.md#loading-can-crash-the-nas).
- **Vision needs a projector (`mmproj`)** next to the model file.
  `Qwen3.6-35B-A3B` reads images with `mmproj-Qwen3.6-35B-A3B-F16.gguf`
  (Unsloth's `mmproj-F16.gguf`, renamed; a Qwen3.5 projector doesn't fit),
  and `GLM-OCR` with `mmproj-GLM-OCR-Q8_0.gguf` from
  `ggml-org/GLM-OCR-GGUF`.
- **`GLM-OCR` is an OCR specialist**, not a chat model: it expects an image
  followed by just `OCR`, and transcribes. `temp 0` and `top-k 1` make it
  deterministic, and `n-predict 4096` stops a reply that loops. paperless-gpt
  can't cap it itself: its `VISION_LLM_MAX_TOKENS` downloads a tokenizer from
  the internet (see
  [`kubernetes/apps/default`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default)).
- **Qwen3.8-27B is dense**: every token reads all 27B weights, against 3B for
  Qwen3.6-35B-A3B. On the 890M it generates about 4.5 tokens/s against 22, and
  reads prompts at about 140 against 675. Qwen3.6-35B-A3B
  stays the default; the 27B is there to compare quality, and thinking on it
  would take minutes per reply.
- **Sampling defaults are Qwen's recommendations**, set per preset for
  non-thinking: temp 0.7, top-p 0.8, presence-penalty 1.5, with top-k 20 and
  min-p 0 for all. Thinking takes temp 1.0 and top-p 0.95, which LiteLLM's
  Thinking model sends. A client that sends its own sampling values overrides
  them.
- **`Qwen3.6-35B-A3B` has no presence-penalty**: paperless
  (`PAPERLESS_AI_LLM_MODEL`) uses it for structured suggestions (titles,
  tags, fields), which repeat quotes, brackets and field names, and a penalty
  pushes the model away from tokens it has already written.
- **`XDG_CACHE_HOME: /tmp/.cache`**: the containers run as `apps` (568),
  whose home is `/`, so Mesa can't write its shader cache without it. The
  cache lives in the container and is lost when it's recreated.
- **`group_add` 44 and 107** are the NAS's `video` and `render` groups, which
  own `/dev/dri/card0` and `renderD128`. Check them with
  `getent group video render` after a TrueNAS upgrade.
- **The embedding model is named after its preset section**: clients
  (paperless's `PAPERLESS_AI_LLM_EMBEDDING_MODEL`) send
  `harrier-oss-v1-0.6b`. Changing the model means re-embedding everything,
  as vectors from different models don't compare.
- **harrier expects an instruction on queries, not on documents**:
  `Instruct: <task>\nQuery: <question>`. Without one it retrieves about as
  well as Qwen3-Embedding-0.6B; with a generic one it scored 6–7 nDCG@10
  points higher on Dutch BEIR-NL (FiQA, SciFact). paperless sends plain
  queries.
- **Image tags are `server-vulkan-bNNNN`**: a `.renovaterc.json5` rule parses
  the build number, so every llama.cpp build is a major update that Renovate
  never auto-merges.

### `99-doco-cd`

doco-cd itself, with `SELF_UPDATE_ENABLED=true`. When a deploy changes this
stack, a Renovate version bump included, doco-cd replaces its own container.
Its default strategy, `auto`, picks the `applier`, because `container_name`
rules out a zero-downtime `scale_out`: a throwaway copy of doco-cd
recreates the container, waits for its healthcheck, and restores the
previous container if the new one never turns healthy. Webhook requests may
get a `503` meanwhile, and the hourly poll catches up. A self-update that
fails isn't retried until the next commit; the reason is in
`sudo docker logs doco-cd`. See
[Self-Updating](https://doco.cd/latest/Advanced/Self-Updating/).

It publishes no ports: its API and webhook are reached through Traefik at
`doco-cd.vwn.app` (port 8880 in the container), and its metrics endpoint
isn't scraped. A stalled doco-cd shows up as a merged change that doesn't
land. So `sync-stacks`, `logs` and `containers` need `00-frr`, `01-dexd` and
`02-traefik` running, and on a fresh NAS they work once doco-cd has deployed
those. The `data` volume (`doco-cd_data`, the repository
cache and the self-update journal) is external, so it survives any change
to the stack.

The secrets doco-cd needs to start at all (the 1Password service account
token, the API key and the webhook secret) can't come from doco-cd.
`just bootstrap nas` writes them to `~/.config/doco-cd/` on the NAS, creates
the volume and the shared `apps` network, and starts this stack only if no
doco-cd from the `99-doco-cd` project is running. After that, doco-cd
manages it. doco-cd reads the secret files only at startup, so a change that
needs a new or changed one needs `just bootstrap nas` run **before** it
merges. `just docker restart-doco-cd` restarts the running container (with
Ansible) without applying anything, and `just docker stop-doco-cd` stops
every stack, the ones its API is reached through last (with Ansible), and
then doco-cd, until `just bootstrap nas` starts it again.
[`bootstrap/docker`](https://github.com/qnimbus/home-lab/tree/main/bootstrap/docker)
has the playbook's details and a fix for a corrupted repository cache.

## Adding a stack

Follow the [Adding a NAS app](../../operations/runbooks/adding-a-nas-app.md)
runbook, or the
[`add-docker-app`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-docker-app/SKILL.md)
skill for the full version with the proxy, network and secret conventions.
Validate locally with:

```sh
docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet
```

Warnings about unset `${VAR}`s are expected; doco-cd provides those at deploy
time.
