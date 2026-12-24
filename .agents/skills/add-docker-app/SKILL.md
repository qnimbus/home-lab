---
name: add-docker-app
description: Use when deploying a new application to the NAS as a Docker Compose stack, or changing an existing stack — docker/nas/NN-<app>/docker-compose.yaml for doco-cd, with its secrets, storage, ports and Traefik route ("deploy X to the NAS", "add a compose stack", "run X in Docker on TrueNAS", "give the X stack a secret", "change the X stack")
---

# Add a Docker Compose App to the NAS

**Changing this skill?** Its short version for people is the runbook `docs/content/operations/runbooks/adding-a-nas-app.md`. When a step, command or common mistake here changes, change the runbook in the same commit.

Scaffolds `docker/nas/NN-<app>/docker-compose.yaml`. doco-cd runs on TrueNAS, deploys every directory one level under `docker/nas/` as a stack (config: `docker/nas/.doco-cd.yaml`): on every push to `main`, through a GitHub webhook, with an hourly poll as fallback. **Merging to `main` is the deploy.**

For an app that belongs in the cluster, use `add-app` instead. The NAS is for what must run next to the storage or keep working when the cluster is down. If the user hasn't said which, ask.

**Changing an existing stack?** Skip Steps 1 and 2. Follow the parts of Steps 3–5 that cover what changes, keep the directory name, and do Steps 6 and 7. Before changing a volume or a data path, tell the user what happens to the data already there: nothing moves it.

Mirror an existing stack instead of inventing structure:

| Reference stack | Shows                                                                          |
| --------------- | ------------------------------------------------------------------------------ |
| `01-dexd`       | Minimal single container, a secret from 1Password                              |
| `02-traefik`    | Named volume, published ports, the `apps` network, a secret under another name |
| `00-frr`        | `network_mode: host`, config files from the repo, added capabilities           |
| `09-exporters`  | Several containers in one stack, host paths mounted read-only                  |
| `10-llama`      | GPU access, a non-root `user:`, files on a dataset, two routed services        |

## How a stack is named

The **directory name is the Compose project name** (`02-traefik`): doco-cd passes it to Compose, and it overrides a top-level `name:` in the file. So:

- Volumes and the default network carry the prefix: `02-traefik_acme`.
- On the NAS it is `docker compose -p 02-traefik ...`. The `just docker` recipes match on the directory name too.
- **Renaming or renumbering a directory creates a new stack.** doco-cd removes the old one (`auto_discovery.delete: true`), and the new one starts with empty volumes. The old named volumes stay behind under the old prefix. Pick the number once.

## Step 1: Gather details

Ask the user (AskUserQuestion) for anything not already given:

1. **App name**, and the **image** repository + tag (upstream's current release)
2. **Port** the app listens on, and whether it gets a **hostname** behind Traefik
3. **Other ports** to publish on the NAS (non-HTTP protocols, metrics)
4. **Persistence**: what the app stores, and whether it must be kept (a dataset) or can be rebuilt (a Docker volume)
5. **Secrets**: the 1Password item name AND its exact field names. Never guess field names
6. **Config files** to mount from the repo
7. **Login**: whether the app supports OIDC (see [Pocket ID login](#pocket-id-login))
8. **Host access**: `network_mode: host`, the Docker socket, capabilities, `privileged`. Only what the app needs

## Step 2: Pick the directory

```bash
ls docker/nas/
```

Take a free `NN-` prefix. It only sorts the directory listing: doco-cd deploys every stack at the same time, and only a `depends_on` in its config makes one wait for another. Infrastructure the others rely on sits low (`00-frr`, `02-traefik`); an ordinary app goes from `10-` up.

## Step 3: Write the compose file

A routed app with a secret and a volume. Drop what the app doesn't need:

```yaml
---
networks:
  apps:
    external: true
services:
  <app>:
    container_name: <app>
    environment:
      <APP_ENV_NAME>: ${<APP>_<FIELD>}
    image: <registry>/<image-repo>:<image-tag>@sha256:<digest>
    labels:
      dexd.enabled: "true"
      traefik.enable: "true"
      traefik.http.routers.<app>.entrypoints: websecure
      traefik.http.routers.<app>.rule: Host(`<app>.vwn.app`)
      traefik.http.services.<app>.loadbalancer.server.port: "<port>"
    networks:
      - apps
    restart: unless-stopped
    volumes:
      - data:/data
volumes:
  data: {}
```

- **Key order is alphabetical at every level** (`docs/content/reference/conventions/sorting.md`), top level included. No `# yaml-language-server` line: Compose files get none.
- **No top-level `name:`**. doco-cd ignores it (see above), and it makes a local `docker compose` disagree with the NAS about the project name.
- **`container_name: <app>`** on every service, so logs and `docker exec` use a stable name. Container names are global on the host: check the name is free (`grep -rh container_name: docker/nas/`).
- **`restart: unless-stopped`** on every service.
- **Image**: registry-qualified (`ghcr.io/...`, `quay.io/...`, `docker.io/...`), pinned by tag and digest. Renovate's `docker-compose` manager updates both together, but it doesn't add a digest to a bare tag. Look both up, never write them from memory:

  ```bash
  docker buildx imagetools inspect <registry>/<image-repo>:<image-tag> --format '{{.Manifest.Digest}}'
  ```

- **`user:`** where the image supports running as non-root.
- **Timezone**: none by default. If local time is part of what the app does (see `docs/content/reference/conventions/timezones.md` for the test), set `TZ: Europe/Amsterdam`. Compose files have no `${CLUSTER_TIMEZONE}`.
- **`${VAR}` is only for secrets** (Step 4). Compose substitutes nothing else here: the `cluster-settings` variables (`${DOMAIN_APP}`, `${NAS_HOST}`) don't exist on the NAS, so write domains and addresses out. A literal `$` in a value is `$$` (see `09-exporters`).

### Config files

Put them in `docker/nas/NN-<app>/config/` and mount them read-only by relative path, as `00-frr` does:

```yaml
volumes:
  - ./config/<file>:/etc/<app>/<file>:ro
```

doco-cd mounts them from its own checkout of the commit and recreates the service when their content changes. **Never mount a relative path the app writes to**: that checkout is replaced on the next deploy and the data goes with it.

### Persistent data

- **A named volume** (`data: {}`, as `02-traefik`'s `acme`) for state that can be rebuilt or is small. It lives in Docker's own dataset and is not backed up by anything in this repo.
- **A dataset** for data that must be kept: `/mnt/tank/Apps/<app>/<vol>`, mounted directly, in the long notation:

  ```yaml
  volumes:
    - bind:
        create_host_path: false
      source: /mnt/tank/Apps/<app>/data
      target: /data
      type: bind
  ```

  `create_host_path: false` makes the deploy fail when the path is missing or misspelled. The short notation (`/mnt/...:/data`) silently creates an empty directory there, and the app starts without its data.

The dataset and its permissions are made in TrueNAS, not from Git. Have the user create it before the merge, owned by the UID the app runs as, and ask them whether their snapshot and backup jobs cover it. `Apps` has datasets from before: if `/mnt/tank/Apps/<app>` exists, ask what is in it before using it.

Data that several apps share stays in its own dataset (`/mnt/tank/AI/models`, `/mnt/tank/Media`). `/mnt/tank/Cluster` and `/mnt/tank/Backup` are not for stacks: they hold the cluster's volumes and the backups.

## Step 4: Secrets

1. Add each one to `external_secrets` in `docker/nas/.doco-cd.yaml`, sorted alphabetically:

   ```yaml
   external_secrets:
     <APP>_<FIELD>: op://homelab/<item>/<FIELD>
   ```

2. Use it in the compose file as `${<APP>_<FIELD>}`.

The map is shared by every stack, so the variable name carries the app prefix; the 1Password field doesn't (`UNIFI_API_KEY: op://homelab/unifi/API_KEY`). Where the app expects another name, map it in `environment` (`02-traefik`: `CLOUDFLARE_DNS_API_TOKEN=${CF_API_TOKEN}`).

doco-cd resolves the references at deploy time with its 1Password service account. Every reference so far is in the `homelab` vault; put a new item there, or the service account may not be able to read it. A reference that doesn't resolve fails the deploy; a `${VAR}` that isn't in the map at all becomes an empty string without an error.

### Secrets the app reads from a file

When the app wants a credential in a file, build the file with a top-level `configs:` block. Never put it in `config/`, which is in Git:

```yaml
configs:
  <app>_credentials:
    content: |
      {"clientid": "${<APP>_OIDC_CLIENT_ID}", "clientsecret": "${<APP>_OIDC_CLIENT_SECRET}"}
  <app>_htpasswd:
    environment: <APP>_HTPASSWD
services:
  <app>:
    configs:
      - source: <app>_credentials
        target: /etc/<app>/credentials.json
      - source: <app>_htpasswd
        target: /etc/<app>/htpasswd
```

- **`environment: <NAME>`** when one secret is the whole file. It takes the variable's name, without `${}`.
- **`content:`** when the file has more in it. Every `${VAR}` is substituted, so a literal `$` is `$$`.

The variables come from `external_secrets`, as above.

## Step 5: Expose it

### HTTP, behind Traefik

The labels in the template are the whole route:

- **Traefik** (`02-traefik`) only picks up containers with `traefik.enable: "true"`, and reaches them over the `apps` network. `just bootstrap nas` (Ansible) creates that network, and every stack, Traefik's included, joins it as `external: true` and publishes **no** HTTP port.
- **`entrypoints: websecure`**: that entrypoint terminates TLS with the `*.vwn.app` wildcard certificate, so the router needs no `tls` labels. Without the label the router also listens on `web-alt` (8080, plain HTTP).
- **Hostname**: `<app>.vwn.app`, one label deep. The wildcard doesn't cover `a.b.vwn.app`. Check that nothing in the cluster already uses the name:

  ```bash
  grep -rnF -e '<app>.vwn.app' -e '<app>.${DOMAIN_APP}' kubernetes/ docker/
  ```

- **DNS**: `dexd.enabled: "true"` makes dexd (`01-dexd`) read the router's `Host()` rule and create `<app>.vwn.app` on the UniFi gateway as a CNAME to `docker.vwn.app`, Traefik's address. No `DNSEndpoint`, and nothing in public DNS: the name resolves on the LAN only.
- **`loadbalancer.server.port`**: the port the app listens on inside the container, quoted.
- A container on a second network also needs `traefik.docker.network: apps`, or Traefik may pick the address it can't reach.

A `network_mode: host` container can't join `apps`, so these labels don't work for it. Ask the user how it should be reached instead of inventing a route.

### Other ports

Only for what isn't HTTP behind Traefik: another protocol, a metrics port Prometheus scrapes, or a port only the cluster uses.

- **TCP** can go through Traefik, with `traefik.tcp.routers.<app>.*` labels, on an entrypoint of its own. That takes a new entrypoint and published port in `02-traefik`, which restarts Traefik for every app. Don't put a catch-all ``HostSNI(`*`)`` router on an existing entrypoint: it takes all the plain traffic there. For one app, publishing the port directly is usually simpler.
- **UDP** is published directly. A protocol that answers from a new port, such as TFTP, breaks behind Traefik's UDP proxy.
- **Publish on the NAS's LAN address** (`"10.10.0.41:<port>:<port>"`), not on Traefik's `10.10.2.100`: only Traefik's own container has the policy route that address needs (see `00-frr`).
- **A port only the cluster uses goes on the storage address** (`"10.200.0.41:<port>:<port>"`), HTTP included, without Traefik: the nodes reach the NAS over the storage network. `03-garage` (S3 on 3900) and `04-zot` (5000) do this.

```bash
grep -rn -A4 "ports:" docker/nas/ --include=*.yaml   # ports already taken by stacks
```

Traefik holds 80, 443 and 8080 on `10.10.2.100`, and TrueNAS uses ports of its own on the NAS addresses: ask the user when unsure whether one is free. A metrics port is scraped from the cluster: add a job to `kubernetes/apps/observability/kube-prometheus-stack/app/scrapeconfig-truenas.yaml`, targeting `${NAS_LAN_HOST}:<port>`.

### Pocket ID login

Traefik has no login in front of it, so an app without one of its own is open to everyone on the LAN. Tell the user when that is the case. An app that supports OIDC signs in through Pocket ID:

- **Issuer**: `https://vanwetten.id`.
- **The user creates the client** in Pocket ID, with the callback URL from the app's documentation (`https://<app>.vwn.app/...`), and restricts it to the groups that may sign in.
- **Credentials**: `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` in the app's own 1Password item, as `<APP>_OIDC_CLIENT_ID` and `<APP>_OIDC_CLIENT_SECRET` in `external_secrets`.

Pocket ID runs in the cluster, so this login doesn't work while the cluster is down. For an app that must keep working then, ask the user whether to keep a local account.

## Step 6: Document it

- **The stack**: add a ``### `NN-<app>` `` section under "Stacks" in `docs/content/platforms/docker/index.md`, in directory order: what it does, its address, where its data is, and what the compose file doesn't explain. Update the section when changing a stack.
- **Other pages** that describe what the stack touches: DNS, storage and backups, networking, monitoring.
- **The stack list** in `CLAUDE.md` (the `docker/` section).

## Step 7: Verify

```bash
docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet   # unset ${VAR} warnings are expected
oxfmt --config=.oxfmtrc.json docker/nas/NN-<app> docker/nas/.doco-cd.yaml
yamllint --config-file .yamllint.yaml docker/nas/NN-<app> docker/nas/.doco-cd.yaml
just docs build
```

Show the user the files. Commit a new stack as `feat(nas): add <app>`, and a later change to one as `<type>(<app>): <what>` (`fix(traefik): ...`).

The merge triggers the deploy through the webhook. The user can check the result, or start a deploy by hand when the webhook didn't arrive or a deploy failed:

```bash
just docker containers     # every stack's containers and their status
just docker logs           # latest log lines per stack
just docker sync-stacks    # poll main now and deploy what changed
```

## Common mistakes

- **Inventing an image tag or digest**: a wrong tag deploys nothing, or the wrong thing. Look both up.
- **A `${VAR}` in the compose file that isn't in `external_secrets`**: it becomes an empty string, and the app starts without its credential.
- **Guessing 1Password field names**: ask for them.
- **Renaming or renumbering a stack directory**: the stack is deleted and recreated with empty volumes.
- **Mounting a relative path for data**: `./data:/data` writes into doco-cd's checkout, which the next deploy replaces.
- **Mounting a dataset in the short notation**: a wrong path becomes an empty directory instead of an error.
- **Publishing the HTTP port as well as routing it**: the published port bypasses Traefik's TLS.
- **Leaving `entrypoints` off the router**: the app is then also served over plain HTTP on 8080.
- **Forgetting `dexd.enabled`**: the route works, but the name doesn't resolve.
- **Declaring `apps` without `external: true`**: Compose makes a second network, `NN-<app>_apps`, that Traefik isn't on.
- **Using `${DOMAIN_APP}` or another cluster variable**: it isn't defined on the NAS and becomes an empty string.
- **Putting the app under a hostname the cluster already routes**: the gateway then holds two answers for one name.
- **Changing `docker/nas/99-doco-cd/docker-compose.yaml` for an app**: that stack is doco-cd itself, and a change to it replaces the deployer.
