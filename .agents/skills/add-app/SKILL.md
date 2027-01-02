---
name: add-app
description: Use when deploying a new application to the cluster — scaffolding a Flux Kustomization plus app-template HelmRelease under kubernetes/apps/ (new app, new service, "add X to the cluster")
---

# Add a New Application

**Changing this skill?** Its short version for people is the runbook `docs/content/operations/runbooks/adding-an-app.md`. When a step, command or common mistake here changes, change the runbook in the same commit.

Scaffolds `kubernetes/apps/<namespace>/<app>/` with a Flux Kustomization (`ks.yaml`) and an app-template HelmRelease. Every value below comes from current repo conventions — when in doubt, mirror a recent real app instead of inventing structure:

| Reference app                       | Shows                                                                 |
| ----------------------------------- | --------------------------------------------------------------------- |
| `kubernetes/apps/default/whoami`    | Minimal stateless app + route                                         |
| `kubernetes/apps/default/homepage`  | Secrets from two 1Password items, config files via configMapGenerator |
| `kubernetes/apps/default/paperless` | Custom probes, dragonfly dependency, kopiur-backed persistence        |

**The templates below are leading, key order included.** Where a template orders keys differently from the alphabetical default in `docs/content/reference/conventions/sorting.md`, follow the template. Keep its order when writing new files, and don't "sort" existing files away from it. The template-specific orders are:

| Section                      | Order                                                                              |
| ---------------------------- | ---------------------------------------------------------------------------------- |
| container `securityContext`  | `allowPrivilegeEscalation`, `readOnlyRootFilesystem`, `capabilities`               |
| ExternalSecret `spec`        | `refreshInterval`, `secretStoreRef`, `target`, `dataFrom`                          |
| ExternalSecret `spec.target` | `name`, `creationPolicy` (only when not the default), `template`                   |
| HelmRelease `spec`           | `interval`, `chartRef`, then as in `docs/content/reference/conventions/sorting.md` |
| Flux Kustomization `spec`    | `targetNamespace`, alphabetical, then `healthChecks`, `healthCheckExprs`           |
| `app/kustomization.yaml`     | `resources`, `configMapGenerator`, `generatorOptions`, then alphabetical           |

Everything the templates don't cover follows `docs/content/reference/conventions/sorting.md`.

Files beyond these templates (`Service`, `PersistentVolumeClaim`, `ScaledObject`, …) still get a `# yaml-language-server` line, built per `docs/content/reference/conventions/yaml-schemas.md`.

## Step 1: Gather details

Ask the user (AskUserQuestion) for anything not already given:

1. **App name** and **namespace** (existing dirs: `ls kubernetes/apps/`)
2. **Image** repository + tag (upstream's current release)
3. **Port** the app listens on, and whether it gets a **route** (hostname); internal (`envoy-internal`, default) or public (`envoy-external`)
4. **Persistence** — does the app store state? (→ kopiur backup component)
5. **Secrets** — env vars from 1Password? (→ ExternalSecret). Get the 1Password item name AND its exact field names — never guess field names
6. **Config files** — mounted config? (→ configMapGenerator + `resources/`)
7. **Dependencies** — other Flux Kustomizations this app needs

## Step 2: Create the files

Layout:

```
kubernetes/apps/<namespace>/<app>/
├── ks.yaml
└── app/
    ├── kustomization.yaml
    ├── ocirepository.yaml
    ├── helmrelease.yaml
    ├── httproute.yaml           # only if routed
    ├── externalsecret.yaml      # only if secrets
    └── resources/               # only if config files
```

### ks.yaml

```yaml
---
# yaml-language-server: $schema=https://schemas.clustrs.dev/kustomize.toolkit.fluxcd.io/kustomization_v1.json
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: &app <app>
spec:
  targetNamespace: <namespace>
  interval: 1h
  path: "./kubernetes/apps/<namespace>/<app>/app"
  prune: true
  sourceRef:
    kind: GitRepository
    name: flux-system
    namespace: flux-system
  healthChecks:
    - apiVersion: helm.toolkit.fluxcd.io/v2
      kind: HelmRelease
      name: *app
      namespace: <namespace>
```

**`healthChecks`:** every Kustomization that holds a HelmRelease checks it, so the Kustomization is Ready only once the release is, and a failed release shows on both. Leave the block out when the Kustomization holds no HelmRelease, or when it uses `wait: true` instead (see below).

**Namespace:** always set `spec.targetNamespace` explicitly, normally to the namespace directory the app lives in. Don't set `metadata.namespace`: the `namespace:` field in the namespace's `kustomization.yaml` stamps it, `flux-system` included.

**`wait`:** omit it for a normal leaf app: it defaults to `false`. Only add `wait: true` when _another_ Kustomization will `dependsOn` this one AND this Kustomization defines no `healthChecks`/`healthCheckExprs` — that is what gives the dependent a real readiness gate. If this Kustomization does define `healthChecks`, leave `wait` unset (setting `wait: true` would make Flux ignore those checks). Depending on another app (e.g. `kopiur` for persistence) does not by itself call for `wait`.

Do not add `commonMetadata` or `timeout`: the app-template chart sets `app.kubernetes.io/*` labels on the workloads, and `cluster-apps` sets `timeout` (15m).

**If the app has persistence**, add these to `spec` (components use `${APP}` and `${KOPIUR_*}` substitutions — see the Kopiur section of `docs/content/infrastructure/storage/backups.md` for all knobs and their defaults):

```yaml
components:
  - ../../../../components/kopiur/backup
postBuild:
  substitute:
    APP: <app>
    # Optional overrides, only when defaults don't fit:
    # KOPIUR_CLAIM: <app>-data      # PVC name (default: <app>)
    # KOPIUR_CAPACITY: 15Gi         # default: 5Gi
    # KOPIUR_SCHEDULE: "H 3 * * *"  # default: hourly, H * * * *
    # KOPIUR_COPYMETHOD: Direct     # default: Snapshot — Direct for PVCs without CSI snapshots (openebs-hostpath, nfs, static PVs)
    # KOPIUR_MOVER_UID: "65534"     # default: 1000 — must match the pod's runAsUser
    # KOPIUR_MOVER_GID: "65534"     # default: 1000 — must match the pod's runAsGroup
```

Don't add a `dependsOn` on `kopiur`/`kopiur-repository` for the backup component. Bootstrap installs the kopiur CRDs, and the webhook accepts a policy whose `nas` ClusterRepository doesn't exist yet. On a fresh cluster the first apply can still fail while kopiur's admission webhook is registered but not yet serving, and Flux's retry picks it up. That one-off failure is accepted over carrying a dependency every backed-up app would need.

A volume on `ceph-block` (the component's default storage class) does get a `dependsOn` on the storage behind it, the accepted exception in `docs/content/reference/conventions/flux-kustomization.md`:

```yaml
dependsOn:
  - name: rook-ceph-cluster
    namespace: rook-ceph
```

Add user-specified dependencies to `dependsOn`. Include `postBuild.substitute.APP` whenever any component is used; omit `components`/`postBuild` entirely otherwise.

### app/kustomization.yaml

```yaml
---
# yaml-language-server: $schema=https://json.schemastore.org/kustomization
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ./externalsecret.yaml # only if secrets
  - ./ocirepository.yaml
  - ./helmrelease.yaml
  - ./httproute.yaml # only if routed
```

**If the app mounts config files**, put them in `resources/` and append:

```yaml
configMapGenerator:
  - name: <app>-config
    files:
      - config.yaml=./resources/config.yaml
generatorOptions:
  disableNameSuffixHash: true
  annotations:
    kustomize.toolkit.fluxcd.io/substitute: disabled # only if the files have their own ${...} syntax
```

Flux substitutes `${VAR}` in a generated ConfigMap like anywhere else, and replaces a variable it doesn't know with nothing. Leave the annotation off when the config files use cluster variables (`${DOMAIN_CLUSTER}` and the like, as homepage's do). Add it when a file has `${...}` of its own that must reach the app untouched (a shell script, an app's own templating).

Name a generated ConfigMap that holds app config `<app>-config` (not `-configmap`); one that holds Helm values for `valuesFrom` is `<app>-values`. Only the `-values` kind gets the `reconcile.fluxcd.io/watch: "Enabled"` label: helm-controller reacts to it for ConfigMaps a HelmRelease references in `valuesFrom`, and ignores it on a mounted one, where Reloader does the restart.

### app/ocirepository.yaml

```yaml
---
# yaml-language-server: $schema=https://schemas.clustrs.dev/source.toolkit.fluxcd.io/ocirepository_v1.json
apiVersion: source.toolkit.fluxcd.io/v1
kind: OCIRepository
metadata:
  name: <app>
spec:
  interval: 1h
  layerSelector:
    mediaType: application/vnd.cncf.helm.chart.content.v1.tar+gzip
    operation: copy
  ref:
    tag: <version>
    digest: sha256:<digest>
  url: oci://ghcr.io/bjw-s-labs/helm/app-template
  verify:
    provider: cosign
    matchOIDCIdentity:
      - issuer: https://token.actions.githubusercontent.com
        subject: ^https://github.com/bjw-s-labs/
```

The chart is pinned by tag and digest and its cosign signature is verified against bjw-s-labs' GitHub Actions identity; Renovate updates tag and digest together.

**Never write `<version>` or `<digest>` from memory** — use the pair the rest of the repo is on:

```bash
/usr/bin/grep -l "bjw-s-labs/helm/app-template" kubernetes/apps/*/*/app/ocirepository.yaml \
  | xargs yq -o=json -I0 '.spec.ref | pick(["tag", "digest"])' | sort | uniq -c | sort -rn | head -1
```

### app/helmrelease.yaml

```yaml
---
# yaml-language-server: $schema=https://raw.githubusercontent.com/bjw-s-labs/helm-charts/main/charts/other/app-template/schemas/helmrelease-helm-v2.schema.json
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: <app>
spec:
  interval: 1h
  chartRef:
    kind: OCIRepository
    name: <app>
  values:
    defaultPodOptions:
      securityContext:
        runAsGroup: 1000
        runAsNonRoot: true
        runAsUser: 1000
    controllers:
      <app>:
        annotations:
          reloader.stakater.com/auto: "true" # only if the pod reads a Secret or ConfigMap
        containers:
          app:
            image:
              repository: <image-repo>
              tag: <image-tag>@sha256:<digest>
            probes:
              liveness: &probes
                enabled: true
                custom: true
                spec:
                  httpGet:
                    path: <health-path>
                    port: &port <port>
              readiness: *probes
            resources:
              requests:
                cpu: 10m
              limits:
                memory: 256Mi
            securityContext:
              allowPrivilegeEscalation: false
              readOnlyRootFilesystem: true
              capabilities:
                drop: ["ALL"]
    service:
      app:
        ports:
          http:
            port: *port
```

**Probes check HTTP**, not just the open port. app-template's default probe is a TCP check, which passes while the app hangs or answers every request with an error. Use the app's health endpoint when it has one (`/health.php` for wallos, `/api/health` and the like); otherwise a path that answers `200` without a login, often `/`. Not a path that redirects to a login page or to the route's hostname, and not one that does real work on every probe. Check the path before committing: `curl -s -o /dev/null -w '%{http_code}' http://localhost:<port><health-path>` against a local run, or from a debug pod. `spec` holds only what differs from the Kubernetes defaults (`periodSeconds: 10`, `timeoutSeconds: 1`, `failureThreshold: 3`). An app that starts slowly adds a `startup` probe with a higher `failureThreshold` (see `default/wallos`) rather than delaying liveness. Keep the default TCP probes (`enabled: true` only) when the app serves no HTTP on that port.

**Resources: a CPU request and a memory limit, no memory request.** Kubernetes then sets the memory request to the limit, so the scheduler reserves what the container may use and its memory isn't overcommitted: it never uses more than it requested, which keeps it among the last pods the kubelet evicts under node memory pressure. The cost is memory reserved and unused, which doesn't matter while the nodes have plenty to spare. Size the limit from what the app uses (`kubectl top pod`) with room for its peaks, not from a chart's example. No CPU limit: CFS throttling slows a container even when the node is idle. Set a lower memory request only when a high limit is there for rare peaks (a large unpack or render) and reserving all of it would waste a node's memory, and give the reason in the namespace's documentation (Step 3, **Docs**), as `default/paperless-gpt` does. Revisit the pattern when a node's requested memory nears its capacity while its actual use stays low (`kubectl describe nodes`, `kubectl top nodes`).

**The pod `securityContext` goes under `defaultPodOptions`**, not under `controllers.<app>.pod`. It then sits at the top of `values` and covers every controller of the release. Use `controllers.<app>.pod.securityContext` only for a controller that must differ from the others in the same release. Adjust `runAsUser`/`runAsGroup` (and capabilities) to what the image requires; drop the pod `securityContext` only if the image genuinely can't run non-root.

Don't set `seccompProfile`: Talos makes `RuntimeDefault` the default for every pod (`defaultRuntimeSeccompProfileEnabled` in `kubernetes/talos/cluster.yaml.j2`).

**An image that must start as root** (its entrypoint runs `usermod`/`chown`, binds a port below 1024, or starts a daemon before dropping to its own user) still gets a container `securityContext`. Keep `allowPrivilegeEscalation: false` and `drop: ["ALL"]`, add back only the capabilities the entrypoint needs, and leave `readOnlyRootFilesystem` out when it writes outside its volumes (see `default/wallos`):

```yaml
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    add:
      - CHOWN
      - SETGID
      - SETUID
    drop: ["ALL"]
```

Don't guess the list: run the image locally with it and check that it starts and serves.

```bash
docker run --rm --cap-drop ALL --cap-add CHOWN --cap-add SETGID --cap-add SETUID \
  --security-opt no-new-privileges <image-repo>:<image-tag>
```

Keep `fsGroup` under `defaultPodOptions.securityContext` for a persistent volume, set `KOPIUR_MOVER_UID`/`KOPIUR_MOVER_GID` to the user the app drops to, and say in the namespace's documentation why the image starts as root.

**Write the registry out**, Docker Hub included: `docker.io/traefik/whoami`, not `traefik/whoami`.

**Pin the image by digest**, in the `tag` value: `<image-tag>@sha256:<digest>`. Renovate keeps a digest current once it is there, updating tag and digest together, but it doesn't add one to a bare tag. Look the digest up, never write it from memory:

```bash
docker buildx imagetools inspect <image-repo>:<image-tag> --format '{{.Manifest.Digest}}'
```

**Optional value blocks** (top-level under `values`, after `defaultPodOptions`, alphabetical: `controllers`, `persistence`, `service`):

Persistence (pairs with the kopiur block in ks.yaml; also add `fsGroup: 1000` + `fsGroupChangePolicy: OnRootMismatch` to `defaultPodOptions.securityContext`):

```yaml
persistence:
  data:
    existingClaim: "${KOPIUR_CLAIM:=${APP}}"
    globalMounts:
      - path: /data
  tmpfs: # writable /tmp for readOnlyRootFilesystem
    type: emptyDir
    globalMounts:
      - path: /tmp
```

Config file mount (pairs with configMapGenerator):

```yaml
persistence:
  config:
    type: configMap
    name: <app>-config
    globalMounts:
      - path: /config/config.yaml
        subPath: config.yaml
        readOnly: true
```

Secrets: add to the container:

```yaml
envFrom:
  - secretRef:
      name: <app>-secret
```

An env value that references another variable (a connection string built from a CNPG Secret, see `default/mail-archiver`): Kubernetes only expands `$(VAR)` when `VAR` is defined earlier in the list, and app-template sorts `env` alphabetically. Put `dependsOn` on the entry that does the referencing; app-template then orders it after the ones it names:

```yaml
env:
  DATABASE_URL:
    value: "postgres://$(DB_USERNAME):$(DB_PASSWORD)@${APP}-postgres-rw/<app>"
    dependsOn:
      - DB_PASSWORD
      - DB_USERNAME
  DB_PASSWORD:
    valueFrom:
      secretKeyRef:
        key: password
        name: <app>-postgres-app
  DB_USERNAME:
    valueFrom:
      secretKeyRef:
        key: username
        name: <app>-postgres-app
```

### app/httproute.yaml (only if routed)

```yaml
---
# yaml-language-server: $schema=https://schemas.clustrs.dev/gateway.networking.k8s.io/httproute_v1.json
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: <app>
spec:
  hostnames:
    - "<app>.${DOMAIN_CLUSTER}"
  parentRefs:
    - name: envoy-internal
      namespace: network
      sectionName: https
  rules:
    - backendRefs:
        - name: <app>
          port: <port>
```

A route is always its own `httproute.yaml`, never app-template's `route:` value. That gives every app the same form whatever its chart (kube-prometheus-stack, forgejo and `network/home-assistant` have routes too), applies a hostname or annotation change without a Helm upgrade, and lets the route point at a Service the release doesn't own, as the KEDA HTTP scaler apps do. For a public app use `envoy-external` and `${DOMAIN_APP}` (`docs/content/reference/conventions/dns-naming.md`). `backendRefs` names the Service, which app-template calls `<app>` when the release has one.

**No login of its own?** A route to a UI that has none gets a Pocket ID login at the gateway: add `components/gateway-oidc` to `ks.yaml` and propose the `<app>-ingress` policy with it, per `docs/content/reference/conventions/gateway-login.md`. Don't write a `securitypolicy.yaml` by hand. Ask the user for the Pocket ID client first.

**Homepage tile** (optional, for an app a person opens in a browser): homepage discovers routes by these annotations, under `metadata`:

```yaml
annotations:
  gethomepage.dev/description: "<what it is, in a few words>"
  gethomepage.dev/enabled: "true"
  gethomepage.dev/group: "<group>"
  gethomepage.dev/icon: "<icon>"
  gethomepage.dev/name: "<Display Name>"
```

Use a group that already exists rather than a new one (`grep -rh "gethomepage.dev/group" kubernetes/apps | sort | uniq -c`). A new group also needs an entry with a `tab` under `layout` in `kubernetes/apps/default/homepage/app/config/settings.yaml`, or it shows on every tab. The icon is a [Simple Icons](https://simpleicons.org) brand (`si-sonarr`) or, when it has none, a [Material Design icon](https://pictogrammers.com/library/mdi/) (`mdi-cash-multiple`), without a colour suffix: Homepage draws those in the theme's gradient, and every tile uses it. Full-colour logos (`plex`, `sh-wallos.svg`) don't match.

### app/externalsecret.yaml (only if secrets)

```yaml
---
# yaml-language-server: $schema=https://schemas.clustrs.dev/external-secrets.io/externalsecret_v1.json
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: <app>
spec:
  refreshInterval: 5m
  secretStoreRef:
    kind: ClusterSecretStore
    name: onepassword
  target:
    name: <app>-secret
    template:
      data:
        SOME_ENV_VAR: "{{ .<APP>_field_name }}"
  dataFrom:
    - extract:
        key: <1password-item>
      rewrite:
        - regexp:
            source: "(.*)"
            target: "<APP>_$1"
```

`metadata.name` is `<app>` and the generated Secret is `<app>-secret`. The prefix, a shared item's prefix, and when to use `data` instead are in `docs/content/reference/conventions/external-secrets.md`. The `.<APP>_<field>` references must use the item's real field names (from Step 1). If the field names weren't provided and you can't ask, insert `<FIXME: 1password field name>` placeholders and call them out.

## Step 3: Register in the namespace kustomization

Add `./<app>/ks.yaml` to `kubernetes/apps/<namespace>/kustomization.yaml` `resources`, in alphabetical position among the app entries (`namespace.yaml` stays first; leave existing entries where they are).

**New namespace?** Create `kubernetes/apps/<namespace>/` with a `namespace.yaml` and `kustomization.yaml` copied from an existing namespace (e.g. `automation`) — set `metadata.name` in `namespace.yaml` to the new namespace and keep its `kustomize.toolkit.fluxcd.io/prune: disabled` annotation, and keep the `components/cluster-settings` component (it also brings the namespace's Flux alerts from `components/alerts`) and the `namespace:` field (no per-namespace kopiur secret is needed: the operator projects the repository password into mover namespaces). Give it no Pod Security labels: the cluster default audits and warns at `baseline`, which an app namespace should pass. Only a namespace whose pods need host access gets `pod-security.kubernetes.io/audit`, `enforce` and `warn` all set to `privileged` (see the Pod Security section of `docs/content/platforms/kubernetes/index.md`).

**Docs:** run `just docs apps`, then replace the new row's `TODO` in `docs/content/platforms/kubernetes/applications.md` with a one-line purpose. The `docs-apps` pre-commit hook fails until both are done. Add the app to its namespace's documentation as well: its section in `docs/content/platforms/kubernetes/app-notes.md` (and its topic page, if it has one) if the namespace is in `NAMESPACE_PAGES` in `docs/scripts/applications.py`, its `README.md` otherwise.

## Step 4: Verify

```bash
kustomize build kubernetes/apps/<namespace>/<app>/app   # must render; ${APP} vars staying literal is expected
yamllint --config-file .yamllint.yaml kubernetes/apps/<namespace>/<app>
just docs apps --check
```

Show the user the created files. Per `AGENTS.md`: in the worktree created for the task, commit without asking; anywhere else, ask first. Commit style: `feat(<app>): deploy`.

## Common mistakes

- **Copying a chart version or image tag from this skill or memory** — always read the current version from the repo (Step 2 command) and upstream.
- **Using volsync** — backups here go through `components/kopiur/backup`.
- **Forgetting `reloader.stakater.com/auto`** on a controller whose pod reads a Secret or ConfigMap (env, `envFrom`, or a mount) — without it, a rotated secret or changed config doesn't restart the pod. Leave it off a controller that reads neither (see `whoami`): there it is dead config.
- **`readOnlyRootFilesystem: true` without a tmpfs** — apps that write to `/tmp` will crash; mount an emptyDir.
- **Skipping the sorting conventions** — key order follows the templates above first, then `docs/content/reference/conventions/sorting.md` for anything they don't cover.
- **Alphabetizing what the templates order differently** — e.g. moving `capabilities` before `readOnlyRootFilesystem`, or `dataFrom` to the top of an ExternalSecret. The template order is the convention, not a mistake to fix.
- **Restating a chart default** — e.g. `strategy: Recreate` on an app-template controller. Leave it out unless something depends on it, and then say so in the namespace's documentation (`docs/content/reference/conventions/helm-values.md`).
- **Renaming env variables to steer the sort** — an `AA_` prefix so a variable is defined before the one that references it. Use `dependsOn` on the referencing entry instead; an unexpanded `$(VAR)` reaches the app as literal text, with no error.
- **Using app-template's `route:` value** — a route is a separate `app/httproute.yaml`, listed in `app/kustomization.yaml`.
- **Putting the pod `securityContext` under `controllers.<app>.pod`** — it goes under `defaultPodOptions`, at the top of `values`.
- **Running a root-starting image with default capabilities, or with a guessed list** — drop `ALL`, add back what a local run shows it needs.
- **Adding a NetworkPolicy/CiliumNetworkPolicy by default, or skipping one an app needs** — only an app in one of the classes in CLAUDE.md's "Network policies" gets one (a route on `envoy-external`, credentials to an outside account, an LLM agent or its tools). Propose it to the user with the other files, and list it on `docs/content/infrastructure/networking/network-policies.md`.
- **Adding `wait`, `commonMetadata`, or `timeout` to `ks.yaml`** — `cluster-apps` sets the timeout, and the app-template chart labels the workloads. Leave `wait` unset unless another Kustomization depends on this one and it has no `healthChecks` (then, and only then, `wait: true`).
