---
description: How the Talos/Kubernetes cluster is laid out, deployed by Flux and validated
---

# Kubernetes

A bare-metal [Talos Linux](https://www.talos.dev) cluster. Flux reconciles
everything under
[`kubernetes/apps`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps)
from `main`: merging a pull request is the deploy.

## Directory layout

```text
kubernetes/apps/<namespace>/
├── kustomization.yaml     # namespace.yaml first, components/cluster-settings, namespace: <namespace>
├── namespace.yaml
└── <app>/
    ├── ks.yaml            # Flux Kustomization: path, dependsOn, postBuild.substitute, components
    └── app/
        ├── kustomization.yaml
        ├── ocirepository.yaml
        ├── helmrelease.yaml
        ├── httproute.yaml       # optional
        ├── externalsecret.yaml  # optional
        └── resources/           # optional, via configMapGenerator
```

## The Flux Kustomization

!!! note "Placeholder"

    To be written: what `cluster-apps` patches onto every Kustomization and
    HelmRelease, and when `dependsOn`, `wait` and `healthChecks` are used.
    Until then, see
    [`CLAUDE.md`](https://github.com/qnimbus/home-lab/blob/main/CLAUDE.md)
    and
    [`flux-kustomization.instructions.md`](https://github.com/qnimbus/home-lab/blob/main/.agents/instructions/flux-kustomization.instructions.md).

## The HelmRelease

!!! note "Placeholder"

    To be written: the app-template conventions (non-root, read-only root
    filesystem, HTTP probes, images pinned by digest, routes in their own
    `httproute.yaml`). Until then, see the
    [`add-app` skill](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-app/SKILL.md).

## Validating changes locally

```bash
kustomize build kubernetes/apps/<namespace>/<app>/app
yamllint --config-file .yamllint.yaml kubernetes/apps/<namespace>/<app>
mise exec -- just k8s apply-ks <namespace> <app>   # render with flate and apply, before merging
```

A pull request gets a rendered diff from konflate and the same checks in CI.

## Pages in this section

- [Talos](talos.md): the machine configuration and node operations.
- [Components](components.md): the reusable kustomize components apps pull in.
- [Applications](applications.md): every app Flux deploys, generated from the
  repository.
- [App Notes](app-notes.md): per-app settings and gotchas the manifests don't
  show.
- [Network policies](network-policies.md): which pods have an egress
  allowlist, why, and which still need one.
- Namespaces: one page per namespace that has moved here from its README.
