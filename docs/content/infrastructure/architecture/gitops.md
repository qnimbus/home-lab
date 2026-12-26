---
description: How Flux, doco-cd and Renovate turn a commit into running state
---

# GitOps

The cluster and the NAS run whatever is on `main`. Flux applies `kubernetes/` to the cluster and doco-cd applies `docker/nas/` to the NAS, a few minutes at most after a change lands. There is no deploy command: getting a commit onto `main` is the deploy.

A commit can get there in two ways:

- **Through a pull request**, the usual way. The pull request is checked before it is merged (see below), and `main` only accepts the merge once the `validate` check passes.
- **By pushing straight to `main`.** The admin role and a GitHub App are on that rule's bypass list, so the owner can push without a pull request, and so can Renovate for the few updates it merges itself ([below](#automerge)). Flux and doco-cd apply the push like any merge, but none of the checks run first: `validate` runs only after the push, and konflate, Claude Review and Image Pull don't run at all. That makes it a route for an urgent fix, not for everyday changes.

```mermaid
graph TD
    renovate["Renovate"] -- "dependency PR" --> pr["Pull request"]
    you["Change in a branch"] --> pr
    you -. "direct push" .-> main
    pr --> validate["validate workflow"]
    pr --> konflate["konflate: rendered diff"]
    pr --> review["Claude Review: verdict"]
    pr --> pull["Image Pull: new images"]
    pr -- "merge" --> main["main"]
    main -- "webhook, or 5m sync" --> flux["Flux"] --> cluster["Cluster"]
    main -- "webhook, or hourly poll" --> doco["doco-cd"] --> nas["NAS stacks"]
```

A pull request gets these checks:

1. **validate** builds every kustomize overlay under `kubernetes/`, checks the result against the schemas, and builds this site ([Tooling & validation](../../reference/tooling.md#github-actions) has every workflow).
2. **konflate** renders the pull request in the cluster and posts a check and a comment with the diff of what Flux would change. Only pull requests labelled `area/kubernetes` that aren't drafts are rendered.
3. **Claude Review** posts a verdict comment, which `just github merge` shows before it merges. In a Claude Code session, `/pr-steward` watches a pull request until it is merged or closed: it rebases it when it conflicts, fixes failing checks, works through the verdict's findings, replying in each thread, and asks for a fresh review with `/bot-review`. It never merges.
4. **Image Pull** pulls the images the change adds onto one node, for a pull request that touches `kubernetes/`. After the merge, Spegel serves them from there to the other nodes, so new pods don't wait for the registry.

!!! note "No workflow lints"

    yamllint, oxfmt and the other linters run only in the [pre-commit hooks](../../reference/tooling.md#pre-commit-hooks) on your own machine. `validate` checks that the manifests render and match their schemas, not how the files are written. So a commit made without the hooks (`git commit --no-verify`, or an edit in GitHub's web editor) reaches `main` unlinted, and nothing reports it.

## Kubernetes: Flux

The [Flux Operator](https://fluxoperator.dev) runs Flux from a `FluxInstance` ([`flux-system/flux-instance`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/flux-instance)), which syncs [`kubernetes/clusters/main`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/clusters/main) from `main` every five minutes, reading the repository as a GitHub App. A push to `main` also reaches `flux-receiver`, a GitHub webhook that starts the sync at once.

`kubernetes/clusters/main/apps.yaml` holds one Kustomization, `cluster-apps`, which points at `./kubernetes/apps`. Flux finds the top-most `kustomization.yaml` in each folder there, so every namespace's folder applies its own `namespace.yaml`, its apps' `ks.yaml` files and the `cluster-settings` component. Each `ks.yaml` is a Flux Kustomization for one app. [Kubernetes](../../platforms/kubernetes/index.md) has the layout of an app folder.

### Cluster-wide defaults

`cluster-apps` patches these onto every Kustomization and HelmRelease it manages, so apps don't repeat them (and [mustn't restate them](../../reference/conventions/helm-values.md)):

| On | Setting | Opt out |
| --- | --- | --- |
| Kustomization | `postBuild.substituteFrom` the namespace's `cluster-settings` ConfigMap | Label `substitution.flux.home.arpa/disabled: "true"` |
| Kustomization | `retryInterval: 2m`, `timeout: 15m` | — |
| Kustomization | `deletionPolicy: WaitForTermination` | — |
| HelmRelease | `maxHistory: 3`, `timeout: 15m` | — |
| HelmRelease | Install `RetryOnFailure`, upgrade `cleanupOnFail` | — |
| HelmRelease | Upgrade `RemediateOnFailure` with 2 retries: a failed upgrade is rolled back | Label `rollback.flux.home.arpa/disabled: "true"` switches it to `RetryOnFailure`. For an app whose upgrades migrate its database: the old version may not run on the new schema, so a rollback makes it worse |
| HelmRelease | `install.crds` and `upgrade.crds: CreateReplace` | Label `crds.flux.home.arpa/disabled: "true"` sets both to `Skip` |
| HelmRelease | `driftDetection.mode: enabled` | Label `drift-detection.flux.home.arpa/disabled: "true"` |
| CNPG `Cluster` | `initdb` instead of recovery from Barman | Opt in: label the Kustomization `components.postgres/cnpg=init` |

!!! warning "Deleting a Kustomization deletes its resources"

    `WaitForTermination` deletes what the Kustomization applied and waits for it to go, even with `prune: false`. To move an app without losing its data, patch `deletionPolicy: Orphan` onto the old Kustomization in the cluster first.

`cluster-apps` itself is the exception: its own `deletionPolicy` is `Orphan`. Deleting it (by renaming it, moving `apps.yaml`, or recreating Flux during a re-bootstrap) leaves every Kustomization it applied running. With `WaitForTermination`, deleting it would delete every app in the cluster, PVCs and databases included. The patch only sets the Kustomizations beneath it, so removing one app still deletes that app.

!!! warning "The substitution opt-out replaces the whole list"

    The `substituteFrom` patch replaces an app's own list, so only an app with a `substituteFrom` of its own (or whose files bootstrap reads verbatim, as Flux's own are) opts out.

!!! warning "`spec.patches` in a `ks.yaml` is dropped"

    The HelmRelease defaults are themselves `spec.patches` on each Kustomization, and they replace an app's own list without an error. To change a resource that a component brings in, put the patch in the app's `app/kustomization.yaml`, where it runs after the components, as [paperless](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/paperless/app/kustomization.yaml) does.

The HelmRelease defaults land on every release, the ones bootstrap installed included, and the CRD policy is explained on [CRDs installed by Helm releases](../../reference/conventions/helm-crds.md).

### Dependencies

A Kustomization `dependsOn` another only when it can't be applied without it: a CRD, or an object the other one creates. Not to wait for something to become ready. [Flux Kustomization conventions](../../reference/conventions/flux-kustomization.md) lists the cases and the accepted exceptions.

Waiting for an operator happens one level down, on the HelmRelease: the [postgres](../storage/postgres.md) and dragonfly components patch a `dependsOn` onto the app's HelmRelease, so the chart is installed only once the operator is. Paperless has both kinds:

```mermaid
graph TD
    ks[/"Kustomization paperless"/] -- creates --> hr("HelmRelease paperless")
    ks -. "dependsOn: CRD (LiteLLMVirtualKey)" .-> litellm[/"Kustomization litellm-operator"/]
    ks -. "dependsOn: storage (accepted exception)" .-> ceph[/"Kustomization rook-ceph-cluster"/]
    hr -. "dependsOn, from the postgres component" .-> cnpg("HelmRelease cloudnative-pg")
```

A Kustomization that isn't Ready pauses every Kustomization that depends on it, so each `dependsOn` at that level ties the app's deploys to another app's health. The HelmRelease's `dependsOn` only holds back the chart: the Kustomization still applies the app's other resources.

### CRDs from bootstrap

Most Kustomizations that create custom resources (a `ServiceMonitor`, an `HTTPRoute`, a `VolumeSnapshot`) need no `dependsOn` on the operator that defines them, because [bootstrap](../../operations/runbooks/bootstrap.md#the-cluster) installs those CRDs before Flux starts:

- **The charts bootstrap installs in full** ([`apps.yaml`](https://github.com/qnimbus/home-lab/blob/main/bootstrap/kubernetes/helmfile/apps.yaml): Cilium, CoreDNS, Spegel, cert-manager, External Secrets, 1Password Connect, the Flux Operator and Flux) bring their own CRDs.
- **For five more charts, bootstrap installs only the CRDs.** [`crds.yaml`](https://github.com/qnimbus/home-lab/blob/main/bootstrap/kubernetes/helmfile/crds.yaml) renders their CRDs and applies them with `kubectl`, without installing the charts themselves: Envoy Gateway (the Gateway API), grafana-operator, kopiur, kube-prometheus-stack (the Prometheus Operator's `monitoring.coreos.com` kinds) and snapshot-controller.

Later, each chart's HelmRelease takes over its CRDs and keeps them up to date. This only matters on a fresh cluster: once installed, the CRDs stay. A resource whose CRD comes from any other chart needs a `dependsOn` on the Kustomization that installs it, or that chart added to `crds.yaml`. The exceptions are the operators behind the database and KEDA components: there a fresh cluster's first apply fails and Flux retries it, as the [`dependsOn` convention](../../reference/conventions/flux-kustomization.md#dont-use-it-for) explains.

### Errors

Every namespace gets a Flux `Provider` and `Alert` from the [`alerts` component](../../platforms/kubernetes/components.md#alerts), which send reconcile errors to Alertmanager ([Alerting](../../operations/alerting/index.md)). An `Alert` only sees its own namespace.

## NAS: doco-cd

[doco-cd](https://github.com/kimdre/doco-cd) runs on the NAS and deploys every directory one level under `docker/nas/` as a Compose stack, configured by [`docker/nas/.doco-cd.yaml`](https://github.com/qnimbus/home-lab/blob/main/docker/nas/.doco-cd.yaml). It reads the public repository over HTTPS without credentials. A push to `main` reaches it through a GitHub webhook relayed by the cluster's `network/doco-cd-webhook` route, and it polls every hour in case the webhook is missed.

- **A removed directory is a removed stack** (`auto_discovery.delete`). Renaming or renumbering one deletes and recreates the stack, which then starts with new, empty volumes unless its data is on a dataset ([Docker](../../platforms/docker/index.md#how-stacks-are-deployed) has why): the `NN-` prefix only orders them.
- **doco-cd deploys itself** (`99-doco-cd`). A merged change to it replaces the container, and the old one comes back if the new one never turns healthy.
- **Secrets are `op://` references** that doco-cd resolves at every deploy ([Secrets](secrets.md#nas-doco-cd)). A doco-cd change that needs a new secret file on the NAS needs `just bootstrap nas` run before it merges.

[Docker](../../platforms/docker/index.md) lists the stacks, and the [Adding a NAS app](../../operations/runbooks/adding-a-nas-app.md) runbook has how to add one.

## Dependencies: Renovate

[Renovate](https://docs.renovatebot.com) runs every hour as a GitHub workflow (`renovate.yaml`) on GitHub's runners. The cluster's `workflow-dispatch` CronJob starts it, because GitHub skips most runs of a scheduled workflow; the workflow's own schedule is only the fallback. It reads [`.renovaterc.json5`](https://github.com/qnimbus/home-lab/blob/main/.renovaterc.json5), which extends [`home-operations/renovate-presets`](https://github.com/home-operations/renovate-presets): the shared defaults, including which managers run and which files each one scans. It opens a pull request for every chart, image, GitHub Action, mise tool and Talos or Kubernetes version, which goes through the same checks as any other change; only the few updates under [Automerge](#automerge) skip that. [Renovate conventions](../../reference/conventions/renovate.md) has when a version needs a `# renovate:` comment, how pre-releases that look like releases are held back, and which images wait three days before Renovate proposes them.

### Automerge

Most updates wait for someone to merge them. A few kinds Renovate merges itself, in two ways:

- **As a pull request, once `validate` passes** (`automergeType: pr`): digest updates of trusted images (bjw-s, home-operations, onedr0p and this repository's own), Traefik digests a day old, patch updates of the media and downloads apps a day old, kube-prometheus-stack minor and patch updates on Monday mornings, and CNPG's PostgreSQL digests on Monday between 06:00 and 10:00.
- **Straight onto `main`, without a pull request or any check** (`automergeType: branch`, `ignoreTests`): GitHub Actions minor, patch and digest updates (three days old, at once for `actions/*` and `renovatebot/*`), Grafana dashboard revisions, and Renovate preset updates. GitHub Actions and presets only change workflows and Renovate's own config. A dashboard revision is a `GrafanaDashboard` under `kubernetes/`, so Flux applies it to the cluster with no check first.

The rules are in [`.renovaterc.json5`](https://github.com/qnimbus/home-lab/blob/main/.renovaterc.json5). An image whose compromise would reach credentials never gets one ([Renovate conventions](../../reference/conventions/renovate.md#a-three-day-hold-where-a-bad-release-costs-most)).

A merged Talos or Kubernetes version is rolled out to the nodes by tuppr: see [Upgrades](../../operations/runbooks/upgrades.md).

### Yanked images

Every 2 hours the [Yanked Images](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/yanked-images.yaml) workflow asks each registry whether it still has every image and OCI chart the repository pins, by tag and by digest: the images flate renders for the cluster (chart defaults included), the `docker/nas` Compose images, and every `ocirepository.yaml`. Upstreams rarely delete a published release. When they do, it has often been withdrawn as compromised, as LiteLLM v1.107.0 was ([BerriAI/litellm#47826](https://github.com/BerriAI/litellm/issues/47826)).

- **Only a not-found opens an issue.** A registry that answers `MANIFEST_UNKNOWN` or `NAME_UNKNOWN` gets one `type/security` issue per reference, naming the files that pin it and what to do next. Rate limits, authentication and network errors only warn.
- **It runs on GitHub's runners**, started on time by the cluster's `workflow-dispatch` CronJob. While the cluster is down only the workflow's own schedule starts it, which GitHub mostly skips.
- **[`just github yanked-images`](../../reference/just-recipes.md#just-github) runs the same check locally**, without opening issues.
