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

What `cluster-apps` patches onto every Kustomization and HelmRelease is on
[GitOps](../../infrastructure/architecture/gitops.md#cluster-wide-defaults).

!!! note "Placeholder"

    To be written: when `dependsOn`, `wait` and `healthChecks` are used.
    Until then, see the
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
| vpn                                                    | `audit`, `enforce` and `warn` all `privileged` | gluetun needs `NET_ADMIN` to build its tunnel                                                                                                                                                                                |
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

A pull request gets a rendered diff from konflate, and CI renders and
schema-checks every Kustomization. CI doesn't run yamllint: only the
pre-commit hook does, so a commit made with the hooks skipped reaches `main`
unlinted.

## Stopping an app

`just k8s stop <namespace> <app>` takes an app down without touching Git, and
`just k8s start <namespace> <app>` brings it back
([recipes](../../reference/just-recipes.md)). `<app>` is the name of its Flux
Kustomization.

- The app's databases keep running: CNPG and Dragonfly belong to their
  operators.
- Jobs that are already running carry on, and so do the workloads of other
  Kustomizations. A stopped app's volume can therefore still be in use. Before
  you change its data,
  [check what else uses it](../../operations/runbooks/wiping-a-volume.md#check-what-else-uses-the-volume).
- The replica counts, CronJob schedules and pauses to restore are kept as
  `stop.home.arpa/*` annotations on the objects, so `start` also works from
  another machine.
- If `stop` fails part-way, run it again, or run `start` to undo it.

Which pods have a network policy, and why, is on
[Network policies](../../infrastructure/networking/network-policies.md).
