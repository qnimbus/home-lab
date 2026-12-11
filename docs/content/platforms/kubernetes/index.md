---
description: How the Talos/Kubernetes cluster is laid out, deployed by Flux and validated
icon: material/kubernetes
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
    [flux-kustomization conventions](../../reference/conventions/flux-kustomization.md).

## The HelmRelease

!!! note "Placeholder"

    To be written: the app-template conventions (non-root, read-only root
    filesystem, HTTP probes, images pinned by digest, routes in their own
    `httproute.yaml`). Until then, see the
    [`add-app` skill](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-app/SKILL.md).

## Pod Security

A namespace's
[Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)
level comes from labels in its `namespace.yaml`, or, without labels, from the
cluster default in the Talos admission config
([`controlplane.yaml.j2`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/controlplane.yaml.j2)):
enforce `privileged`, audit and warn `baseline`.

| Namespaces                                             | Labels                                         | Why                                                                                                                                                                                                                          |
| ------------------------------------------------------ | ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| kube-system, network, observability, rook-ceph, system | `audit`, `enforce` and `warn` all `privileged` | Their pods need host access: the control plane, Cilium, Spegel and the etcd defrag job; the Tailscale subnet router; node-exporter, fluent-bit, kguardian and smartctl-exporter; Ceph; the CSI drivers, local-path helper pods and the GPU driver |
| flux-system                                            | `warn: restricted`                             | Set by flux-operator. The namespace comes from bootstrap and has no `namespace.yaml`                                                                                                                                         |
| every other namespace                                  | none                                           | App namespaces: nothing in them needs more than `baseline`                                                                                                                                                                   |

`baseline` forbids privileged containers, host namespaces, `hostPath`
volumes, host ports, capabilities beyond a small safe set and an unconfined
AppArmor profile. The privileged namespaces set `audit` and `warn` as well as
`enforce`: otherwise the cluster default audits them at `baseline`, and their
pods violate it all day.

In the app namespaces a violation is admitted, but recorded in the API
server's audit log, and fires `PodSecurityBaselineViolation` (see
[Alerting](../../operations/alerting/index.md#cluster-and-hardware)). Its metric
has no namespace, so find the pod with
[`just k8s pss-violations`](../../reference/just-recipes.md#just-k8s). It means an
app asks for host access: check whether it needs it before admitting it for
good.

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
- [AI](ai.md): the LiteLLM gateway, its models, keys and MCP servers, and the
  Hermes agent.

Which pods have a network policy, and why, is on
[Network policies](../../infrastructure/networking/network-policies.md).
