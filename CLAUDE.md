# CLAUDE.md

@AGENTS.md

## Repository overview

A personal home infrastructure monorepo, not an application: a bare-metal Talos/Kubernetes cluster (GitOps via Flux), Docker Compose stacks on a TrueNAS host (GitOps via doco-cd), and the Ansible/Talos/just tooling that bootstraps and operates both. "Correct" means manifests render and lint cleanly. Validation is split between lefthook pre-commit hooks and GitHub Actions (`.github/workflows/validate.yaml`): `kustomize build`, `yamllint`, `flux-schema` (the `gitops-repo-audit` skill's vendored `scripts/validate.sh`), `kubeconform`, `jactionlint`, `zizmor` and `shellcheck`. Rendered PR diffs come from konflate, running in-cluster.

mise pins the tools (`.mise/config.toml`) and sets `KUBECONFIG`, `TALOSCONFIG` and `FLATE_PATH` to repo-local paths. Its `postinstall` hook runs `lefthook install` and installs the Ansible collections from `ansible/requirements.yaml`.

**In a worktree, those paths still point at the main checkout** unless the command runs through mise: an agent session inherits the environment of the shell that launched it, and mise only re-resolves them in an interactive shell. `flate` and `just k8s apply-ks`/`delete-ks` then render `main`'s manifests, not the worktree's, without any warning. Run them as `mise exec -- <command>`, or set `FLATE_PATH="$PWD/kubernetes/clusters/main"`.

## Commands

`just` (`.justfile`) is the command runner. Recipes are namespaced by module; `just` lists them all.

| Module              | File                                          | For                                                                                                                                               |
| ------------------- | --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `just k8s`          | `kubernetes/mod.just`                         | day-2 cluster operations                                                                                                                          |
| `just k8s cilium`   | `kubernetes/apps/kube-system/cilium/mod.just` | `flows`/`drops`: follow Hubble flows; `audit`: policy audit mode for an app's pods until Ctrl-C; `audited`/`enforce`: find and end a leftover one |
| `just k8s database` | `kubernetes/apps/database/mod.just`           | `dump`/`restore`: `pg_dump`/`pg_restore` against a CNPG cluster                                                                                   |
| `just talos`        | `kubernetes/talos/mod.just`                   | Talos node operations                                                                                                                             |
| `just bootstrap`    | `bootstrap/mod.just`                          | end-to-end bring-up                                                                                                                               |
| `just docker`       | `docker/mod.just`                             | NAS doco-cd operations                                                                                                                            |
| `just docs`         | `docs/mod.just`                               | docs site: `serve`, `build` (strict, like CI), `apps`                                                                                             |
| `just github`       | `.github/mod.just`                            | the `RUNNER` repo variable (`runner*`), `merge`                                                                                                   |

Recipes whose name doesn't say it all:

- `just k8s sync hr|ks|gitrepo|ocirepo|es` forces Flux/ExternalSecrets reconciliation; `sync-hr`/`sync-ks`/`sync-es <ns> <name>` does one resource.
- `just k8s apply-ks`/`delete-ks <ns> <ks>` renders a Flux Kustomization locally via `flate` and applies/deletes it.
- `just k8s db-backup <ns> <app>` takes a manual CNPG backup of an `<app>-postgres` cluster.
- `just k8s cron-minute <name>` gives a stable pseudo-random cron minute.
- `just github merge [ask|<pr>]` rebases and merges open, non-draft PRs one at a time, waiting for checks after each rebase. Before each one it shows the title, the author and Claude Review's latest verdict, flagged when the PR was pushed to after that review, and asks. `ask`, the default, goes through every open PR; a number does just that one. Merging is the deploy.
- `just talos gen-talosconfig` recovers the talosconfig from 1Password.
- `just bootstrap cluster` brings the cluster up end to end. `just bootstrap nas` runs the Ansible playbook that (re)deploys doco-cd on TrueNAS; `just docker restart-doco-cd` restarts it, and `just docker sync-stacks` makes it poll `main` now.

Validating one app or stack:

```bash
kustomize build kubernetes/apps/<namespace>/<app>/app     # must render (${APP}-style vars staying literal is expected)
yamllint --config-file .yamllint.yaml kubernetes/apps/<namespace>/<app>
docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet   # unset ${VAR} warnings are expected
```

Pre-commit hooks (lefthook, `.lefthook.yaml`) run on `git commit`, on staged files: `mise fmt`, `mise lock`, `oxfmt` for JSON/Markdown/YAML (`*.sops.yaml` and `docs/content/**` excluded) followed by `yamllint` (its `braces`/`quoted-strings` rules are set to agree with oxfmt), `shellcheck`, `jactionlint`, `zizmor`, `renovate-config-validator` for `.renovaterc.json5`, and `docs-apps`, which fails when the generated app tables are out of date (see `docs/` below). CI runs the same hooks via `lefthook run`.

## Architecture

### `kubernetes/` — Flux-managed cluster state

`kubernetes/clusters/main/apps.yaml` defines one top-level Flux `Kustomization`, `cluster-apps`, which points at `./kubernetes/apps` and recurses: it finds the top-most `kustomization.yaml` in each app directory and applies everything it references.

`cluster-apps` patches cluster-wide defaults onto _every_ Kustomization/HelmRelease it manages, so apps don't repeat them:

- `postBuild.substituteFrom` the `cluster-settings` ConfigMap, looked up in the Kustomization's own namespace (it comes from `components/cluster-settings`, which every namespace's `kustomization.yaml` pulls in). Opt out with `substitution.flux.home.arpa/disabled: "true"`, but only for an app with its own `substituteFrom` (the patch replaces the whole list) or one whose files bootstrap reads verbatim (see `kubernetes/clusters/README.md`).
- `retryInterval: 2m`, `timeout: 15m`, and `deletionPolicy: WaitForTermination`: deleting a Kustomization deletes its resources and waits (up to `timeout`) until they're gone. It deletes even with `prune: false`, so moving an app without losing its data needs a temporary `deletionPolicy: Orphan` patched onto the old live Kustomization first.
- HelmRelease install/upgrade `CreateReplace`/`RetryOnFailure`/`RemediateOnFailure` (`crds.flux.home.arpa/disabled: "true"` sets the CRD policy to `Skip`, for a release whose `crds/` CRDs another release owns), and `driftDetection: enabled` (opt out with `drift-detection.flux.home.arpa/disabled: "true"`).
- a Flux Kustomization labelled `components.postgres/cnpg=init` gets its CNPG `Cluster` rewritten to a plain `initdb` bootstrap instead of Barman recovery, for a new database with no backup yet.

Each namespace directory's `kustomization.yaml` lists its own `namespace.yaml` first in `resources` (the Namespace, with `kustomize.toolkit.fluxcd.io/prune: disabled` and any namespace-specific labels such as PodSecurity levels), pulls in `components/cluster-settings`, and sets `namespace: <namespace>`. That stamps `metadata.namespace` onto every child Flux Kustomization, so `ks.yaml` files don't set it. Each `ks.yaml` does set `spec.targetNamespace` explicitly. **Exception: `flux-system`** has no `namespace.yaml`. The namespace comes from bootstrap, and a `namespace.yaml` would make Flux manage the `flux-system` Namespace itself. Don't "fix" this by adding one.

Each app lives at `kubernetes/apps/<namespace>/<app>/`. Scaffold a new one with the `add-app` skill, mirroring a recent real app:

```text
<app>/
├── ks.yaml                # Flux Kustomization — path, dependsOn, postBuild.substitute (APP etc.), optional components
└── app/
    ├── kustomization.yaml
    ├── ocirepository.yaml     # pins the chart version (app-template: oci://ghcr.io/bjw-s-labs/helm/app-template)
    ├── helmrelease.yaml       # values: controllers/service/persistence, built on bjw-s-labs/app-template
    ├── httproute.yaml         # optional — Gateway API route; always this file, never app-template's `route:` value
    ├── externalsecret.yaml    # optional — pulls 1Password fields via the `onepassword` ClusterSecretStore
    └── resources/             # optional — files wired in via configMapGenerator
```

`kubernetes/components/` holds reusable kustomize components, each with a README:

- `cluster-settings`: the per-namespace wiring above; it also pulls in `alerts`.
- `alerts`: a Flux `Provider` + `Alert` per namespace that sends Flux errors to Alertmanager. An `Alert` only sees its own namespace.
- `postgres`: a dedicated CNPG cluster per app, parameterized via the consuming `ks.yaml`'s `postBuild.substitute`.
- `dragonfly`: a dedicated Dragonfly per app (`${APP}-dragonfly`), plus an optional `authentication` sub-component. The operator lives in `apps/database/dragonfly`.
- `kopiur/backup`: a PVC per app that is backed up to the NAS and refilled from the latest backup when created.
- `gpu`: a `ResourceClaimTemplate` (`${APP}-gpu`) for the Intel GPU.
- `keda/http-scaler`, `keda/nfs-scaler`, `keda/smb-scaler`, `nfs`.

`kubernetes/talos/` holds the Talos machine-config Jinja templates (rendered with `minijinja-cli` + 1Password `op inject`, see `.justfile`'s `template` recipe) and `version.yaml`, the pinned Talos/Kubernetes versions `kubernetes/talos/mod.just` uses.

### `docker/` — Compose stacks on the TrueNAS host

Deployed by [doco-cd](https://github.com/kimdre/doco-cd), which runs on TrueNAS, polls this repo's `main` over HTTPS without credentials (the repo is public), and auto-discovers one-directory-deep stacks under `docker/nas/` (config: `docker/nas/.doco-cd.yaml`). Each stack is `docker/nas/NN-<app>/docker-compose.yaml` with image tags inline (Renovate's `docker-compose` manager tracks them). The `NN-` prefix is ordering only: renaming or renumbering a directory deletes and recreates the stack, anonymous volumes included, so keep it stable. The stacks: `00-frr` (BGP peering with the UniFi gateway), `01-dexd` (writes the LAN DNS records for Traefik routes), `02-traefik` (TLS and routing for `<app>.vwn.app`), `09-exporters` (node-exporter and smartctl-exporter, scraped by kube-prometheus-stack), `10-llama` (llama.cpp chat and embedding servers on the NAS GPU, started on demand) and `99-doco-cd` (doco-cd itself).

doco-cd deploys its own stack, `99-doco-cd` (`SELF_UPDATE_ENABLED`): a merged change to it, a version bump included, replaces the doco-cd container, and the old container comes back if the new one never turns healthy. `just bootstrap nas` writes the secret files it reads at startup and starts it only when no doco-cd runs from that project. A change that needs a new or changed secret file on the NAS (a doco-cd breaking change) needs `just bootstrap nas` run **before** merging, so the new container finds it.

### `bootstrap/` and `ansible/` — initial provisioning

`bootstrap/mod.just` orchestrates cluster bring-up (Talos config → K8s bootstrap → kubeconfig → base Secrets/CRDs via `bootstrap/kubernetes/{kustomize,helmfile}` → apps via helmfile) and NAS bootstrap (`bootstrap/docker/nas/bootstrap.yaml`, using `ansible/inventory.yaml`). The helmfiles carry no versions or values of their own: they read each release's chart, version and values from its `kubernetes/apps/<ns>/<app>/app/` manifests, so bootstrap installs exactly what Flux later reconciles. See `bootstrap/README.md` and its per-area READMEs.

### `docs/` — documentation site

A [Zensical](https://zensical.org) site (`docs/zensical.toml`, pages in `docs/content/`, recipes in `docs/mod.just`) that the folder READMEs are moving into, one folder at a time. Until a folder has moved, its `README.md` is its documentation. A moved folder's page sits at its repository path under `docs/content/` (`kubernetes/apps/cert-manager` → `docs/content/kubernetes/apps/cert-manager.md`), and its README shrinks to a summary and a link to the page. Wherever an instruction or skill says "the folder's README", it means that page for a moved folder. A new page goes into the `nav` in `docs/zensical.toml`.

- **Links** from a page to repository files are full GitHub URLs, because the site can't link outside `docs/content`. Links between pages stay relative, and `just docs build` (`zensical build --strict`, also run in validate) fails on a broken one.
- **The app tables** in `docs/content/kubernetes/applications.md` are generated from `kubernetes/apps` by `docs/scripts/applications.py` (`just docs apps`): one row per app directory, with its exposure (from the gateways its routes use) and the components its `ks.yaml` pulls in. Only the Purpose column is written by hand. A new app gets `TODO`, and the `docs-apps` hook fails until it is filled in. A new component needs a label in the script's `COMPONENTS`.
- **oxfmt skips `docs/content/`.** Python-Markdown needs 4-space indents for nested lists and admonitions, and reformatting the generated tables would fail `docs-apps`.
- **It is published to GitHub Pages at `https://docs.clustrs.dev`** by `.github/workflows/docs.yaml` on every push to `main` that touches `docs/` or the zensical pin. Pull requests only build it, in validate. The custom domain is set in the repository's Pages settings; the DNS records are in `qnimbus/infrastructure` (see `dns-naming`). Preview locally with `just docs serve`.

### GitOps flow

Renovate (`.renovaterc.json5`, extends `home-operations/renovate-presets`) opens PRs for dependency updates: chart versions, image tags, Talos/K8s versions, mise tools, GitHub Actions.

On a PR, konflate (`kubernetes/apps/flux-system/konflate/`) receives a GitHub webhook, renders the PR with flate, and posts a "Konflate" check plus a rendered-diff comment. Its UI is public at `konflate.${DOMAIN_APP}` (no auth; the repo is public) and internal at `konflate.${DOMAIN_CLUSTER}`.

`.github/workflows/claude-review.yaml` has Claude review every same-repo, non-draft PR (on open, ready and reopen, and on each Renovate push) and post one verdict comment with inline findings; the owner commenting `/bot-review` requests a fresh review. It reads its OAuth token from `op://GitHub/claude-review/CLAUDE_CODE_OAUTH_TOKEN`. `just github merge` shows the verdict before each merge.

**Merging to `main` is the deploy.** Flux reconciles `kubernetes/apps` on its own interval, and doco-cd polls and redeploys the `docker/nas` stacks. There is no separate deploy step.

### Secrets

Runtime secrets are never committed in plaintext.

- **Kubernetes:** External Secrets Operator + 1Password Connect (`ClusterSecretStore: onepassword`) create Secrets from `ExternalSecret` resources. A value that must reach `${VAR}` substitution without going into the plaintext `cluster-settings` ConfigMap comes from an ExternalSecret too, via that app's own `substituteFrom` (see `network/cloudflare-tunnel`).
- **Docker Compose:** secrets go under `external_secrets` in `docker/nas/.doco-cd.yaml` as `op://homelab/<item>/<field>` references, resolved at deploy time by doco-cd's 1Password service account and consumed as `${VAR_NAME}`. Its own service-account token, webhook secret and API key are placed on the host by `just bootstrap nas`.
- **Locally:** `op` (1Password CLI) serves `just template`, bootstrap and Talos flows via `op inject`.

### Network policies

The cluster has **no default-deny**, and most apps have no policy. A pod gets an egress allowlist when it falls in one of these classes:

- **It holds credentials to an outside account that cost money or reach beyond the app:** a paid API key, a GitHub App key, a Cloudflare, Tailscale or UniFi token, 1Password, the backup repository.
- **It runs an LLM agent, serves one tools, or acts on what a model returns.**
- **It is reachable from the internet:** an HTTPRoute on `envoy-external`.

A policy also limits ingress only where a server without authentication of its own sits behind one that has it, as the MCP servers do behind LiteLLM: then only that front may connect.

Every policy, and every pod in a class that doesn't have one yet, is listed on the docs site's [network policies](docs/content/kubernetes/network-policies.md) page, which also has how to write and test one. Don't add a policy outside these classes, or a namespace-wide default-deny, unless the user asks; a policy for a pod in a class is still proposed to the user first, not added unasked.

- **A policy is a `CiliumNetworkPolicy`** in a `ciliumnetworkpolicy.yaml` next to the pod's other manifests, named `<app>-egress` when it limits egress only and `<app>` when it limits both directions.
- **Once a policy selects a pod, all other traffic in that direction is dropped.** `CiliumEgressPolicyDenied` and `CiliumIngressPolicyDenied` fire on every drop and name both ends, so a missing rule shows up as an alert, not only as a timeout.
- **Hostname rules (`toFQDNs`) need the DNS rule** (`rules: dns: [{matchPattern: "*"}]`) on the policy's CoreDNS entry, and CoreDNS without `autopath`, which is why it has none.

Policies an operator or chart would create stay off: Flux, Dragonfly and Rook's are switched off, gone, or deleted by a postRenderer patch, because they don't appear in Git and drop traffic nobody planned for. Don't re-enable them; `kubernetes/apps/flux-system/README.md` and `kubernetes/components/dragonfly/README.md` say what broke, and `kubernetes/apps/rook-ceph/README.md` how the ceph-csi-operator's is removed. A chart that ships a policy without a switch to turn it off gets the same patch: a `$patch: delete` with `target: {kind: NetworkPolicy}`, which does nothing when the chart renders none. A patch that names the policy without a `target` fails the Helm upgrade when nothing matches.

Accepted exception: an operator policy that can't be told to skip, where deleting it only makes the operator recreate it. Only the user decides on a new one.

- **`rook-ceph/rook-ceph.rbd.csi.ceph.com-ctrlplugin`**, from the ceph-csi-operator. It denies all ingress to the RBD controller plugin, which listens on no port, and leaves egress open. See `kubernetes/apps/rook-ceph/README.md`.

Why: this is a single-user homelab running trusted workloads, so stopping a compromised pod from moving to other services, which needs every pod covered, isn't worth a default-deny. An egress allowlist has a different goal that works pod by pod: a compromised image or a misled agent in that pod can't send its credentials out or fetch more code. The classes are the pods where that matters: the ones holding what is worth stealing, the ones acting on text they don't control, and the ones anyone can reach.
