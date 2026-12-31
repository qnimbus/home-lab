# CLAUDE.md

@AGENTS.md

## Repository overview

A personal home infrastructure monorepo, not an application: a bare-metal Talos/Kubernetes cluster (GitOps via Flux), Docker Compose stacks on a TrueNAS host (GitOps via doco-cd), and the Ansible/Talos/just tooling that bootstraps and operates both. "Correct" means manifests render and lint cleanly. mise pins the tools, lefthook runs the pre-commit hooks, and GitHub Actions validates every PR. The docs site's [Tooling & validation](docs/content/reference/tooling.md) page has what each tool, hook and workflow does and the commands to validate by hand. Keep it current when changing any of them.

**Before committing, check what you changed yourself:** CI doesn't lint, it only validates the rendered manifests and the generated docs, so a commit made with the hooks skipped reaches `main` unlinted.

```bash
kustomize build kubernetes/apps/<namespace>/<app>/app     # must render; ${APP}-style variables stay literal
yamllint --config-file .yamllint.yaml <changed paths>
docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet   # warnings about unset ${VAR}s are expected
```

**In a worktree, run `flate` and `just k8s apply-ks`/`delete-ks` as `mise exec -- <command>`.** An agent session inherits the main checkout's `FLATE_PATH`, so they would render `main`'s manifests without any warning (the page has why).

## Commands

`just` (`.justfile`) is the command runner. Recipes are namespaced by module: `just` lists them all with what each does, `just <module>` one module's. The docs site's [Just recipes](docs/content/reference/just-recipes.md) page has the same, by module, with each module's source file.

**A recipe's `[doc]` is its only documentation**, and a module's is the comment above its `mod` line. The page is generated from them by `just docs recipes`, and the `docs-recipes` hook fails while it is out of date or a public recipe has no `[doc]`. So when adding or changing a recipe:

- Write the `[doc]` as one line without a full stop: what it does and to what, its side effects (deletes, restarts), what its arguments mean and default to, and a trap a user would otherwise hit. A sentence an agent can act on, not a title: "Force one Flux HelmRelease to reconcile now", not "Sync HelmRelease".
- Don't repeat what the page derives: the arguments come from the signature, and _Asks first_ from `[confirm]`.
- Know-how that doesn't fit a line (when to use a recipe, a workflow across several) goes on the docs page of what it works on, linking to the recipe page, as [network policies](docs/content/infrastructure/networking/network-policies.md) does for `just k8s cilium`. Comments in a justfile are for whoever changes the recipe.

## Architecture

### `kubernetes/` — Flux-managed cluster state

`kubernetes/clusters/main/apps.yaml` defines one top-level Flux `Kustomization`, `cluster-apps`, which points at `./kubernetes/apps` and recurses: it finds the top-most `kustomization.yaml` in each app directory and applies everything it references.

`cluster-apps` patches cluster-wide defaults onto _every_ Kustomization/HelmRelease it manages, so apps don't repeat them:

- `postBuild.substituteFrom` the `cluster-settings` ConfigMap, looked up in the Kustomization's own namespace (it comes from `components/cluster-settings`, which every namespace's `kustomization.yaml` pulls in). Opt out with `substitution.flux.home.arpa/disabled: "true"`, but only for an app with its own `substituteFrom` (the patch replaces the whole list) or one whose files bootstrap reads verbatim (see `kubernetes/clusters/README.md`).
- `retryInterval: 2m`, `timeout: 15m`, and `deletionPolicy: WaitForTermination`: deleting a Kustomization deletes its resources and waits (up to `timeout`) until they're gone. It deletes even with `prune: false`, so moving an app without losing its data needs a temporary `deletionPolicy: Orphan` patched onto the old live Kustomization first. `cluster-apps` itself is `Orphan`, so deleting or recreating it leaves every app running.
- HelmRelease `maxHistory: 3` (Helm release Secrets were half of etcd's live data), install/upgrade `CreateReplace`/`RetryOnFailure`/`RemediateOnFailure` (rolling back a failed upgrade is deliberate, whatever the vendored `gitops-knowledge` skill says; `rollback.flux.home.arpa/disabled: "true"` switches a release whose upgrades migrate a database to `RetryOnFailure`; `crds.flux.home.arpa/disabled: "true"` sets the CRD policy to `Skip`, for a release whose `crds/` CRDs another release owns), and `driftDetection: enabled` (opt out with `drift-detection.flux.home.arpa/disabled: "true"`).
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
- `database/postgres`: a dedicated CNPG cluster per app, parameterized via the consuming `ks.yaml`'s `postBuild.substitute`.
- `database/dragonfly`: a dedicated Dragonfly per app (`${APP}-dragonfly`), plus an optional `authentication` sub-component. The operator lives in `apps/database/dragonfly`.
- `kopiur/backup`: a PVC per app that is backed up to the NAS and refilled from the latest backup when created.
- `gateway-oidc`: a Pocket ID login on the app's HTTPRoute `${APP}`, through an Envoy Gateway `SecurityPolicy` (see the `gateway-login` convention).
- `gpu`: a `ResourceClaimTemplate` (`${APP}-gpu`) for the Intel GPU.
- `keda/http-scaler`, `keda/nfs-scaler`, `keda/smb-scaler`, `nfs`.

`kubernetes/talos/` holds the Talos machine-config Jinja templates (rendered with `minijinja-cli` + 1Password `op inject`, see `.justfile`'s `template` recipe) and `version.yaml`, the pinned Talos/Kubernetes versions `kubernetes/talos/mod.just` uses.

### `docker/` — Compose stacks on the TrueNAS host

Deployed by [doco-cd](https://github.com/kimdre/doco-cd), which runs on TrueNAS, deploys on every push to `main` through a GitHub webhook (with an hourly poll as fallback), reads this repo over HTTPS without credentials (it is public), and auto-discovers one-directory-deep stacks under `docker/nas/` (config: `docker/nas/.doco-cd.yaml`). Each stack is `docker/nas/NN-<app>/docker-compose.yaml` with image tags inline (Renovate's `docker-compose` manager tracks them). The `NN-` prefix only sorts the directory listing: doco-cd deploys every stack at the same time, and only a `depends_on` in its config makes one wait for another. Renaming or renumbering a directory deletes and recreates the stack, which starts with new, empty volumes unless its data is on a dataset, so keep it stable. The stacks: `00-frr` (BGP peering with the UniFi gateway), `01-dexd` (writes the LAN DNS records for Traefik routes), `02-traefik` (TLS and routing for `<app>.vwn.app`), `03-garage` (S3 object storage, with garage-ui to manage it), `04-zot` (read-only pull-through cache for container images), `09-exporters` (node-exporter and smartctl-exporter, scraped by kube-prometheus-stack), `10-llama` (llama.cpp chat and embedding servers on the NAS GPU, started on demand) and `99-doco-cd` (doco-cd itself).

doco-cd deploys its own stack, `99-doco-cd` (`SELF_UPDATE_ENABLED`): a merged change to it, a version bump included, replaces the doco-cd container, and the old container comes back if the new one never turns healthy. `just bootstrap nas` writes the secret files it reads at startup and starts it only when no doco-cd runs from that project. A change that needs a new or changed secret file on the NAS (a doco-cd breaking change) needs `just bootstrap nas` run **before** merging, so the new container finds it.

### `bootstrap/` and `ansible/` — initial provisioning

`bootstrap/mod.just` orchestrates cluster bring-up (Talos config → K8s bootstrap → kubeconfig → base Secrets/CRDs via `bootstrap/kubernetes/{kustomize,helmfile}` → apps via helmfile) and NAS bootstrap (`bootstrap/docker/nas/bootstrap.yaml`, using `ansible/inventory.yaml`). The helmfiles carry no versions or values of their own: they read each release's chart, version and values from its `kubernetes/apps/<ns>/<app>/app/` manifests, so bootstrap installs exactly what Flux later reconciles. See `bootstrap/README.md` and its per-area READMEs.

### `docs/` — documentation site

A [Zensical](https://zensical.org) site (`docs/zensical.toml`, pages in `docs/content/`, recipes in `docs/mod.just`) that the folder READMEs are moving into, one folder at a time. Until a folder has moved, its `README.md` is its documentation. A moved folder's documentation goes on the page that covers it, and its README shrinks to a summary and a link to that page. Under `kubernetes/` and `docker/` those are the Platforms pages, as on bykaj's site: every moved namespace gets a `## <namespace>` section in App Notes (`kubernetes/apps/cert-manager` → `docs/content/platforms/kubernetes/app-notes.md#cert-manager`) that starts with how its apps sign in, followed by a note per app the manifests don't explain. A large namespace can also get a topic page (`ai` → the AI page), and a namespace that is one piece of the infrastructure is documented on the Infrastructure page that covers its subject (`rook-ceph` → Storage → Rook-Ceph, `database` → Storage → PostgreSQL, `external-secrets` → Architecture → Secrets); its App Notes section then keeps the sign-in table and a link. `NAMESPACE_PAGES` in `docs/scripts/applications.py` lists the moved namespaces, each pointing at its App Notes section. There are no pages per namespace. A component (`kubernetes/components/<name>`) gets a `## <name>` section on `docs/content/platforms/kubernetes/components.md`, unless an Infrastructure page covers its subject (`kopiur` → Storage → Backups, `postgres` → Storage → PostgreSQL, `nfs` → Storage): then it is documented there, and its Components section keeps two lines and a link. There are no pages per component either. The root `README.md` is only a landing page: the overview, the components, the GitOps flow and the hardware are on Infrastructure's Architecture and Hardware pages. The rest sits at its repository path under `docs/content/`. Wherever an instruction or skill says "the folder's README", it means that page for a moved folder. The repository's conventions are pages under `docs/content/reference/conventions/`. Agents get each one through `.claude/rules/` once they touch a file it covers; `AGENTS.md` lists them and imports the two that load in every session. A new page goes into the `nav` in `docs/zensical.toml`.

- **Read [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) before writing or editing a page.** Less is more: concise and clear, without dropping anything the reader needs.
- **Every section's `index.md` carries an `icon:`** in its front matter, a `material/<name>` from the bundled Material Design Icons, so the nav shows the site's structure. Reuse bykaj's icon where their docs have the same section. A page that isn't a section index gets none.
- **Links** from a page to repository files are full GitHub URLs, because the site can't link outside `docs/content`. Links between pages stay relative, and `just docs build` (`zensical build --strict`, also run in validate) fails on a broken one.
- **The app tables** in `docs/content/platforms/kubernetes/applications.md` are generated from `kubernetes/apps` by `docs/scripts/applications.py` (`just docs apps`): one row per app directory, with its exposure (from the gateways its routes use, and whether it has a LoadBalancer address) and the components its `ks.yaml` pulls in. Only the Purpose column is written by hand. A new app gets `TODO`, and the `docs-apps` hook fails until it is filled in. A new component needs a label in the script's `COMPONENTS`.
- **oxfmt skips `docs/content/`.** Python-Markdown needs 4-space indents for nested lists and admonitions, and reformatting the generated tables would fail `docs-apps` and `docs-recipes`.
- **Glossary terms are highlighted and linked on every page.** `docs/content/reference/glossary.md` holds the entries (`Term { #slug }` and a `:   ` definition, sorted case-insensitively). `just docs glossary` (`docs/scripts/glossary.py`) generates `docs/includes/abbreviations.md` from it, which the snippets extension appends to every page: Python-Markdown's `abbr` turns each term, and its plural, into a tooltip with the first sentence of its definition, and `assets/javascripts/glossary.js` links the first one on each page to its entry and removes the tooltip from a term inside a link or a heading. The `docs-glossary` hook fails while that file is out of date or an anchor isn't its term's slug. Add a term when a page uses one a reader may not know.
- **It is published to GitHub Pages at `https://docs.clustrs.dev`** by `.github/workflows/docs.yaml` on every push to `main` that touches `docs/` or the zensical pin. Pull requests only build it, in validate. The custom domain is set in the repository's Pages settings; the DNS records are in `qnimbus/infrastructure` (see `dns-naming`). Preview locally with `just docs serve`; `--diff` shows what changed since `origin/main` (or `--base <ref>`) in red and green.

### GitOps flow

Renovate (`.renovaterc.json5`, extends `home-operations/renovate-presets`) opens PRs for dependency updates: chart versions, image tags, Talos/K8s versions, mise tools, GitHub Actions.

On a PR, konflate (`kubernetes/apps/flux-system/konflate/`) receives a GitHub webhook, renders the PR with flate, and posts a "Konflate" check plus a rendered-diff comment. Its UI is public at `konflate.${DOMAIN_APP}` (no auth; the repo is public) and internal at `konflate.${DOMAIN_CLUSTER}`.

Claude Review posts a verdict comment on every PR, and `just github merge` shows it before each merge. The other workflows are on the [Tooling & validation](docs/content/reference/tooling.md#github-actions) page.

**Merging to `main` is the deploy.** Flux reconciles `kubernetes/apps` on its own interval, and doco-cd redeploys the changed `docker/nas` stacks when GitHub's webhook reports the push. There is no separate deploy step.

### Secrets

Runtime secrets are never committed in plaintext.

- **Kubernetes:** External Secrets Operator + 1Password Connect (`ClusterSecretStore: onepassword`) create Secrets from `ExternalSecret` resources. A value that must reach `${VAR}` substitution without going into the plaintext `cluster-settings` ConfigMap comes from an ExternalSecret too, via that app's own `substituteFrom` (see `network/cloudflare-tunnel`).
- **Docker Compose:** secrets go under `external_secrets` in `docker/nas/.doco-cd.yaml` as `op://homelab/<item>/<field>` references, resolved at deploy time by doco-cd's 1Password service account and consumed as `${VAR_NAME}`. Its own service-account token, webhook secret and API key are placed on the host by `just bootstrap nas`.
- **Locally:** `op` (1Password CLI) serves `just template`, bootstrap and Talos flows via `op inject`.

The docs site's [Secrets](docs/content/infrastructure/architecture/secrets.md) page has all four paths, GitHub Actions' included.

### Network policies

The cluster has **no default-deny**, and most apps have no policy. A pod gets an egress allowlist when it falls in one of the first three classes, and an ingress policy in the fourth:

- **It holds credentials to an outside account that cost money or reach beyond the app:** a paid API key, a GitHub App key, a Cloudflare, Tailscale or UniFi token, 1Password, the backup repository.
- **It runs an LLM agent, serves one tools, or acts on what a model returns.**
- **It is reachable from the internet:** an HTTPRoute on `envoy-external`.
- **It sits behind the gateway login** (`components/gateway-oidc`): ingress only, an `<app>-ingress` policy that admits the gateway, the kubelet's probes and the apps that call it, so nothing reaches the app without signing in.

A policy also limits ingress only where a server without authentication of its own sits behind one that has it, as the MCP servers do behind LiteLLM: then only that front may connect.

Every policy, and every pod in a class that doesn't have one yet, is listed on the docs site's [network policies](docs/content/infrastructure/networking/network-policies.md) page, which also has how to write and test one. Don't add a policy outside these classes, or a namespace-wide default-deny, unless the user asks; a policy for a pod in a class is still proposed to the user first, not added unasked.

- **A policy is a `CiliumNetworkPolicy`** in a `ciliumnetworkpolicy.yaml` next to the pod's other manifests, named `<app>-egress` when it limits egress only, `<app>-ingress` when it limits ingress only, and `<app>` when it limits both directions.
- **Once a policy selects a pod, all other traffic in that direction is dropped.** `CiliumEgressPolicyDenied` and `CiliumIngressPolicyDenied` fire on every drop and name both ends, so a missing rule shows up as an alert, not only as a timeout.
- **Hostname rules (`toFQDNs`) need the DNS rule** (`rules: dns: [{matchPattern: "*"}]`) on the policy's CoreDNS entry, and CoreDNS without `autopath`, which is why it has none.

Policies an operator or chart would create stay off: Flux, Dragonfly and Rook's are switched off, gone, or deleted by a postRenderer patch, because they don't appear in Git and drop traffic nobody planned for. Don't re-enable them. `kubernetes/apps/flux-system/README.md` and the docs site's [Components → dragonfly](docs/content/platforms/kubernetes/components.md#dragonfly) explain what such a policy breaks. The [Rook-Ceph](docs/content/infrastructure/storage/ceph.md) page explains how the ceph-csi-operator's policy is removed. A chart that ships a policy without a switch to turn it off gets the same patch: a `$patch: delete` with `target: {kind: NetworkPolicy}`, which does nothing when the chart renders none. A patch that names the policy without a `target` fails the Helm upgrade when nothing matches.

Accepted exception: an operator policy that can't be told to skip, where deleting it only makes the operator recreate it. Only the user decides on a new one.

- **`rook-ceph/rook-ceph.rbd.csi.ceph.com-ctrlplugin`**, from the ceph-csi-operator. It denies all ingress to the RBD controller plugin, which listens on no port, and leaves egress open. See [Rook-Ceph](docs/content/infrastructure/storage/ceph.md).

Why: this is a single-user homelab running trusted workloads, so stopping a compromised pod from moving to other services, which needs every pod covered, isn't worth a default-deny. An egress allowlist has a different goal that works pod by pod: a compromised image or a misled agent in that pod can't send its credentials out or fetch more code. The classes are the pods where that matters: the ones holding what is worth stealing, the ones acting on text they don't control, and the ones anyone can reach.
