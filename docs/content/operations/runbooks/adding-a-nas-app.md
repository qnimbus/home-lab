---
description: Deploy a new Docker Compose stack to the TrueNAS host through doco-cd
---

# Adding a NAS App

The short version. The full one is the
[`add-docker-app`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-docker-app/SKILL.md)
skill. The NAS is for what must run next to the storage or keep working when
the cluster is down; everything else goes in the cluster
([Adding an app](adding-an-app.md)).

doco-cd deploys every directory one level under
[`docker/nas/`](https://github.com/qnimbus/home-lab/tree/main/docker/nas) as a
stack, on every push to `main` (a GitHub webhook, with an hourly poll as
fallback). Merging is the deploy.

## Reference stacks

| Stack                                                                                      | Shows                                                                      |
| ------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------- |
| [`01-dexd`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/01-dexd)               | A minimal single container with a secret from 1Password                    |
| [`02-traefik`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/02-traefik)         | A named volume, published ports, the `apps` network                        |
| [`00-frr`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/00-frr)                 | `network_mode: host`, config files from the repository, added capabilities |
| [`09-exporters`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/09-exporters)     | Several containers in one stack, host paths mounted read-only              |
| [`10-llama`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/10-llama)             | GPU access, a non-root `user:`, files on a dataset                         |

## Steps

1. **Pick the directory:** a free `NN-` prefix under `docker/nas/`, from `10-`
   up for an ordinary app. The directory name is the Compose project name, so
   pick it once: renaming or renumbering it deletes the stack and recreates it
   with empty volumes.
2. **Write `docker-compose.yaml`:** keys sorted alphabetically, no top-level
   `name:`, `container_name` and `restart: unless-stopped` on every service,
   and the image pinned by tag and digest.
3. **Secrets:** add each one to `external_secrets` in
   [`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml)
   as `<APP>_<FIELD>: op://homelab/<item>/<FIELD>`, and use it as
   `${<APP>_<FIELD>}`. A `${VAR}` missing from that map becomes an empty
   string without an error. For an app that reads a secret from a file, build
   the file with a top-level `configs:` block.
4. **Expose it:** join the external `apps` network and add the Traefik and
   `dexd.enabled` labels for `<app>.vwn.app`. Publish no HTTP port. Another
   protocol's port is published on `10.10.0.41`. A port only the cluster uses
   goes on the storage address `10.200.0.41` instead, without Traefik, as
   Garage's S3 API and Zot do. Traefik adds no login: use
   the app's own, through Pocket ID where it supports OIDC.
5. **Data that must be kept** goes on a dataset, `/mnt/tank/Apps/<app>/<vol>`,
   created in TrueNAS before the merge. Mount it with
   `create_host_path: false`, so a wrong path fails the deploy instead of
   starting the app without its data. A named volume isn't backed up.
6. **Document it:** add a section for the stack to
   [Docker](../../platforms/docker/index.md#stacks), and update the other
   pages it affects.
7. **Validate:**

    ```bash
    docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet
    yamllint --config-file .yamllint.yaml docker/nas/NN-<app> docker/nas/.doco-cd.yaml
    just docs build
    ```

8. **Open a pull request and merge.** The merge triggers the deploy. Check it,
   or start one by hand if it didn't come:

    ```bash
    just docker containers
    just docker logs
    just docker sync-stacks    # deploy what changed on main now
    ```

## Common mistakes

- **A cluster variable** (`${DOMAIN_APP}`) in a compose file: it isn't defined
  on the NAS and becomes an empty string.
- **A relative path for data** (`./data:/data`): it writes into doco-cd's
  checkout, which the next deploy replaces.
- **Leaving out `dexd.enabled`:** the route works, but the name doesn't
  resolve.
- **Changing `99-doco-cd` for an app:** that stack is doco-cd itself.
