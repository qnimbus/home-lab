---
description: Docker Compose stacks on the NAS, deployed by doco-cd
icon: material/docker
---

# Docker

The TrueNAS host runs a few services as Docker Compose stacks, one directory
each under
[`docker/nas/`](https://github.com/qnimbus/home-lab/tree/main/docker/nas).

!!! note "Placeholder"

    This page will hold how the stacks are deployed, routed and secured.
    Until then, the
    [Adding a NAS app](../../operations/runbooks/adding-a-nas-app.md)
    runbook and
    [Secrets](../../infrastructure/architecture/secrets.md#the-nas-doco-cd) cover the details.

## Stacks

| Stack | What it runs |
| --- | --- |
| [`00-frr`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/00-frr) | BGP peering with the UniFi gateway |
| [`01-dexd`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/01-dexd) | Writes the LAN DNS records for Traefik routes |
| [`02-traefik`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/02-traefik) | TLS and routing for `<app>.vwn.app` |
| [`09-exporters`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/09-exporters) | node-exporter and smartctl-exporter, scraped by kube-prometheus-stack |
| [`10-llama`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/10-llama) | llama.cpp chat and embedding servers on the NAS GPU, started on demand |
| [`99-doco-cd`](https://github.com/qnimbus/home-lab/tree/main/docker/nas/99-doco-cd) | doco-cd itself, which updates its own stack |

[doco-cd](https://github.com/kimdre/doco-cd) polls this repository's
`main` and deploys every stack under `docker/nas/`, configured by
[`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml).
The `NN-` prefix only orders the stacks: renaming or renumbering a
directory deletes and recreates the stack, anonymous volumes included.
