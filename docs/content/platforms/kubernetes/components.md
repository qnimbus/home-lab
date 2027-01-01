---
description: The reusable kustomize components that apps pull in from their ks.yaml
---

# Components

Reusable [kustomize components](https://kubectl.docs.kubernetes.io/guides/config_management/components/)
in [`kubernetes/components`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components).
An app pulls one in from its `ks.yaml` and sets its variables there:

```yaml
spec:
  components:
    - ../../../../components/gpu
  postBuild:
    substitute:
      APP: *app
```

`cluster-settings` is the exception: it goes in each namespace's
`kustomization.yaml`, not in `ks.yaml`, and it brings `alerts` with it.

The [Applications](applications.md) tables show which app uses which component.
To list the apps that use one, search for its folder under
`kubernetes/components`, for example:

```bash
grep -rl components/database/dragonfly kubernetes/apps
```

| Component | What it does |
| --- | --- |
| [`alerts`](#alerts) | Sends a namespace's Flux errors to Alertmanager |
| [`cluster-settings`](#cluster-settings) | Gives a namespace the cluster-wide `${VAR}` values |
| [<code>database/<wbr>dragonfly</code>](#dragonfly) | A Redis-compatible cache per app |
| [`gateway-oidc`](#gateway-oidc) | A Pocket ID login in front of an app's route |
| [`gluetun`](#gluetun) | The secrets and egress policy of an app that goes out through AirVPN |
| [`gpu`](#gpu) | A claim on the node's Intel GPU |
| [`keda`](#keda) | Scales an app to zero while idle or while the NAS is unreachable |
| [<code>kopiur/<wbr>backup</code>](../../infrastructure/storage/backups.md#kopiur) | A volume with hourly backups to the NAS |
| [`nfs`](../../infrastructure/storage/index.md#the-nfs-component) | A volume on the NAS without backups |
| [<code>database/<wbr>postgres</code>](../../infrastructure/storage/postgres.md) | A CloudNative-PG database per app |

## alerts

[:simple-github: components/alerts](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/alerts){ .source-link }

Sends Flux reconciliation errors to Alertmanager, which
[pushes them to a phone](../../operations/alerting/index.md#routing). There is
nothing to add: [`cluster-settings`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/cluster-settings/kustomization.yaml)
pulls it into every namespace.

Each namespace gets:

- **`Provider` `alertmanager`:** posts to kube-prometheus-stack's Alertmanager
  in `observability`.
- **`Alert` `alertmanager`:** `error` events from every `FluxInstance`,
  `GitRepository`, `HelmRelease`, `Kustomization` and `OCIRepository`.

It is one per namespace because an `Alert` only sees its own namespace: an
event source takes no wildcard namespace.

- **The address needs the `/api/v2/alerts/` path.** Alertmanager's root
  answers `405 Method Not Allowed`.
- **A wrong address fails silently**, because a `Provider` has no status. Look
  for `failed to send notification` in the `notification-controller` logs.
- **Some errors are dropped:** failed DNS lookups of GitHub, TCP dial timeouts
  and unreachable hosts, which clear on the next retry, and messages matching
  `waiting.*socket`.

To test it, create a Kustomization that is bound to fail, because its `path`
doesn't exist. **This sends a real notification to the phone.**

1. Create it:

    ```bash
    kubectl apply -f - <<'EOF'
    apiVersion: kustomize.toolkit.fluxcd.io/v1
    kind: Kustomization
    metadata:
      name: alert-test
      namespace: default
    spec:
      interval: 10m
      path: ./does-not-exist
      prune: false
      sourceRef:
        kind: GitRepository
        name: flux-system
        namespace: flux-system
    EOF
    ```

2. After a minute, read the controller's logs:

    ```bash
    kubectl -n flux-system logs deploy/notification-controller --since=5m
    ```

    It worked if the log shows `dispatching event` for `alert-test`, with no
    `failed to send notification` after it, and Alertmanager shows an alert for
    `alert-test`.

3. Delete it:

    ```bash
    kubectl -n default delete kustomization alert-test
    ```

## cluster-settings

[:simple-github: components/cluster-settings](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/cluster-settings){ .source-link }

Gives a namespace the `cluster-settings` ConfigMap, the cluster-wide values
behind Flux's `${VAR}` substitution, and pulls in [`alerts`](#alerts).

In the namespace's `kustomization.yaml`:

```yaml
components:
  - ../../components/cluster-settings
```

That is all: `cluster-apps`
[adds the substitution](../../infrastructure/architecture/gitops.md#cluster-wide-defaults)
to every Flux Kustomization, which reads the ConfigMap from its own namespace.
**If a namespace lacks the component, Flux reports no error:** the lookup is
optional, so nothing warns you that the values are missing.

[`configmap.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/cluster-settings/configmap.yaml)
lists the values. By name:

| Keys | Hold |
| --- | --- |
| `DOMAIN_*` | DNS zones: see [DNS naming](../../reference/conventions/dns-naming.md) |
| `*_HOST` | Addresses of devices outside the cluster, one key per network the device is on<br>(`NAS_HOST`, `NAS_LAN_HOST`) |
| `*_CIDR` | Networks, for allow-lists |
| `LB_IP_*` | Reserved LoadBalancer addresses |
| `CLUSTER_TIMEZONE` | For apps that need local time: see [Timezones](../../reference/conventions/timezones.md) |

- **Everything here is public plaintext.** A value that mustn't be committed
  comes [from an ExternalSecret](../../infrastructure/architecture/secrets.md)
  instead.
- **An undefined variable becomes an empty string**, without an error. Check
  the render after adding one.
- **Keep `MAIL_FROM_ADDRESS` in the `notifications.vanwetten.id` domain.** The
  [SMTP relay](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/mail)
  and Resend both reject mail sent from another domain.
- **A changed value applies right away:** the ConfigMap's watch label
  reconciles the Kustomizations that use it.

## dragonfly

[:simple-github: components/database/dragonfly](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/database/dragonfly){ .source-link }

Gives an app its own Dragonfly, a Redis-compatible cache, run by the operator
in [`database`](../../infrastructure/storage/postgres.md#the-database-namespace).

The component adds:

- **`Dragonfly` `${APP}-dragonfly`:** one replica, at
  `${APP}-dragonfly.<namespace>.svc:6379`.
- **`PodMonitor` `${APP}-dragonfly`:** scrapes its metrics on port 9999.
- **A `dependsOn` on the app's HelmRelease**, for `dragonfly-operator` in
  `database`.

In the app's `ks.yaml`:

```yaml
spec:
  components:
    - ../../../../components/database/dragonfly
  postBuild:
    substitute:
      APP: *app
```

For a password, also add
`../../../../components/database/dragonfly/authentication`.

| Variable | Required | Purpose |
| --- | --- | --- |
| `APP` | yes | Names the instance and its PodMonitor |
| `DRAGONFLY_PASSWORD_SECRET` | with `authentication` | Secret whose `password` key is the password |

- **Nothing is persisted.** A restarted pod starts empty.
- **Each instance holds up to 512 MiB**, its memory limit. When it is full,
  writes fail with an out-of-memory error: old entries aren't evicted.
- **The HelmRelease needs a `spec.dependsOn`**, even an empty one
  (`dependsOn: []`). The component adds an entry to it, and fails without it.
- **Add a health check** for the `Dragonfly` (`status.phase == 'Ready'`) when
  the app can't start without it, as
  [paperless](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/paperless/ks.yaml)
  does.
- **The component adds no network policy.** If you add an ingress policy for the
  instance, allow all three of its clients: the app, the Dragonfly operator and
  Prometheus. A rule for only one, such as Prometheus for metrics, blocks the
  other two.
- **Instances in one namespace are spread across nodes.** The number on any two
  nodes differs by at most one. A new pod that would break this stays `Pending`,
  even when a fuller node has room for it.
- **Version checks are off** (`--version_check=false`), so Dragonfly sends no
  daily usage report to `version.dragonflydb.io`.

## gateway-oidc

[:simple-github: components/gateway-oidc](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/gateway-oidc){ .source-link }

Puts a Pocket ID login in front of a web UI that has no login of its own,
through Envoy Gateway's OIDC support: the app needs no change. When an app
gets it, and what it doesn't cover, is set by this repository's
[Gateway login convention](../../reference/conventions/gateway-login.md).

The component adds:

- **`SecurityPolicy` `${APP}`:** runs the OIDC flow on every request to the
  HTTPRoute `${APP}`.
- **`ExternalSecret` `${APP}-oidc`:** creates the Secret `${APP}-oidc`
  (`client-id`, `client-secret`) from `OIDC_CLIENT_ID` and
  `OIDC_CLIENT_SECRET` in the 1Password item `${APP}`.

The only variable is `APP`, which is required. It names the route, the 1Password
item, the policy and the Secret.

- **Create the Pocket ID client before merging**, or the route answers with
  an error instead of the app: see
  [Gateway login](../../reference/conventions/gateway-login.md#before-merging).
- **Signing out** at `/oauth2/logout` clears the gateway's session cookies for that
  host. The Pocket ID session stays signed in, so the next visit gets in
  without a prompt.
- **The login only protects the route.** A pod in the cluster can still call
  the app's Service directly, without signing in. So each app on this
  component also needs an ingress policy that limits which pods may connect:
  see [what the login doesn't cover](../../reference/conventions/gateway-login.md#what-it-doesnt-cover).

## gluetun

[:simple-github: components/gluetun](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/gluetun){ .source-link }

For an app that may reach the internet only through AirVPN, over WireGuard. It
adds two resources:

- the Secret `${APP}-vpn-secret`, with gluetun's settings and the keys from the
  1Password item `${APP}`
- the policy `${APP}-egress`, which lets the pod connect to the chosen AirVPN
  servers on UDP 1637 and to nothing else, DNS included. The one addition is
  ICMP "destination unreachable" to those servers, which the pod answers with
  when their packets still arrive after the tunnel restarts

The component doesn't add gluetun itself: copy the `gluetun` init container,
`dnsPolicy` and `dnsConfig` from
[slskd's HelmRelease](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/vpn/slskd/app/helmrelease.yaml),
and set `FIREWALL_INPUT_PORTS` to the ports the app serves inside the cluster.

The 1Password item needs these fields, from a WireGuard device of its own in
AirVPN:

| Field | Value |
| --- | --- |
| `WIREGUARD_PRIVATE_KEY` | `PrivateKey` from the generated config |
| `WIREGUARD_PRESHARED_KEY` | `PresharedKey` from the generated config |
| `WIREGUARD_ADDRESSES` | The IPv4 `Address`, with its `/32` |
| `FORWARDED_PORT` | A port reserved under AirVPN's Ports for that device |

- **The app goes in the [`vpn`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/vpn) namespace.**
  gluetun needs `NET_ADMIN`, which `baseline` Pod Security forbids.
- **The servers are in the 1Password item `airvpn`**, which all apps share:
  `SERVER_NAMES` (two names, comma-separated), and their IPv4 addresses in
  `SERVER_1_IP` and `SERVER_2_IP`. gluetun takes the addresses from the server
  list in its image. If an update changes one, the tunnel stays down until the
  item has the new address.
- **The app's `ks.yaml` reads the addresses** through `substituteFrom` from
  `airvpn-servers-secret`, as
  [slskd's](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/vpn/slskd/ks.yaml)
  does. Without it the policy gets placeholder addresses and no tunnel comes
  up.
- **A second app needs its own device, keys and port.** The account is shared,
  a device isn't.
- **The app's ingress policy is its own**, next to its HelmRelease.

## gpu

[:simple-github: components/gpu](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/gpu){ .source-link }

Gives an app a claim on the Intel GPU of its node, for transcoding and other
GPU work, through Dynamic Resource Allocation and the
[Intel GPU resource driver](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/system/intel-gpu-resource-driver).

The component adds the `ResourceClaimTemplate` `${APP}-gpu`. From it,
Kubernetes makes a claim for each of the app's pods, and that claim covers every
Intel GPU on the pod's node.

Add it in `ks.yaml` as [above](#components), with `APP` set. Then, in the app's
`helmrelease.yaml` (app-template), name the claim on the pod and hand it to the
container:

```yaml
defaultPodOptions:
  resourceClaims:
    - name: gpu
      resourceClaimTemplateName: "${APP}-gpu"
controllers:
  <app>:
    containers:
      app:
        resources:
          claims:
            - name: gpu
```

- **Label the app's namespace `resource.kubernetes.io/admin-access: "true"`.**
  The claim asks for admin access to the GPU (`adminAccess: true`), which
  Kubernetes allows only in a namespace with this label. Without it, Kubernetes
  rejects the `ResourceClaimTemplate`. For an example, see the
  [`media` namespace](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/media/namespace.yaml).
- **Several pods can use the same GPU at once.** An admin-access claim doesn't
  reserve the GPU, so other pods can claim it too. Kubernetes doesn't divide its
  capacity between them: the node's graphics driver takes turns running their
  work, so a busy pod slows the others down.
- **A pod that stays `Pending` may be waiting for the GPU.** It can't start
  until Kubernetes allocates its claim. Check that the Intel GPU resource driver
  is running on the node and that the node has an Intel GPU.

## keda

[:simple-github: components/keda](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/keda){ .source-link }

Three components that scale an app to zero with KEDA:

| Component | Scales the app to zero |
| --- | --- |
| `http-scaler` | After 30 minutes without requests; the next request starts it |
| `nfs-scaler` | While the NAS doesn't answer on NFS |
| `smb-scaler` | While the NAS doesn't answer on SMB |

**An app takes only one**, or its own `scaledobject.yaml`, because KEDA allows
one `ScaledObject` per workload. Each targets the workload named `${APP}`.

Whichever you take, the app's HelmRelease must ignore `/spec/replicas` in drift
detection. Otherwise Flux undoes KEDA's scaling by restoring the replica count.
Add this to the app's `helmrelease.yaml`:

```yaml
spec:
  driftDetection:
    ignore:
      - paths: ["/spec/replicas"]
        target:
          kind: Deployment
```

### http-scaler

[:simple-github: components/keda/http-scaler](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/keda/http-scaler){ .source-link }

For a tool a person opens now and then, not a service other workloads call:
the first request after an idle period waits for the pod to start.

```yaml
spec:
  components:
    - ../../../../components/keda/http-scaler
  dependsOn:
    - name: keda-add-ons-http
      namespace: system
  postBuild:
    substitute:
      APP: *app
```

The app also needs the following. For a working example, see
[pgAdmin](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/database/pgadmin/app).

- **An `InterceptorRoute` named `${APP}`** that scales on `requestRate`. Don't
  scale on concurrency: the app then never starts, because the "starting" page
  answers too fast to be counted. The `dependsOn` above makes sure this
  resource type exists first.
- **An HTTPRoute that sends traffic to `keda-add-ons-http-interceptor-proxy`**
  in `system`, instead of to the app's Service.
- **Permission for that route to reach the proxy.** Add the app's namespace to
  the add-on's
  [`ReferenceGrant`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/keda/app-http-add-on/referencegrant.yaml).
  Without it, the browser gets a 500 and the app never starts.
- **`gethomepage.dev/external: "true"` on the HTTPRoute**, if the app has a
  Homepage tile. Without it, the tile shows an error while the app is scaled
  down. Don't use `siteMonitor` instead: its requests wake the app.

### nfs-scaler and smb-scaler

[:simple-github: components/keda/nfs-scaler](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/keda/nfs-scaler){ .source-link }
[:simple-github: components/keda/smb-scaler](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/keda/smb-scaler){ .source-link }

For an app that is useless, or harmful, without its NAS share. To add one:

1. In `ks.yaml`, add the component for the protocol the app mounts, as
   [above](#components), with `APP` set.
2. In `helmrelease.yaml`, [ignore `/spec/replicas`](#keda).

Removing the component restores the app's own replica count.

Both scale on the
[blackbox probes](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/blackbox-exporter/app/probes.yaml)
of the NAS. Their cooldown is 30 seconds, the same as the probe interval, so
even one failed probe may restart the app.

### Moving a service the components use

The components reach other services at fixed addresses, set in each component's
`scaledobject.yaml`:

- `http-scaler`, setting `scalerAddress`:
  `keda-add-ons-http-external-scaler.system:9090`
- `nfs-scaler` and `smb-scaler`, setting `serverAddress`:
  `http://kube-prometheus-stack-prometheus.observability.svc.cluster.local:9090`

If you rename one of these services or move it to another namespace, change the
address in the component too. For example, if Prometheus moves from
`observability` to `monitoring`, replace `.observability.` with `.monitoring.` in
the `serverAddress` of both `nfs-scaler` and `smb-scaler`.

Moving the KEDA HTTP add-on out of `system` takes more than that. In each app
that uses `http-scaler`, also change `system` to the new namespace in the
`backendRefs` of its HTTPRoute and in the `dependsOn` of its `ks.yaml`.

## kopiur

[:simple-github: components/kopiur/backup](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/kopiur/backup){ .source-link }

A volume that is backed up hourly to the NAS, and refilled from the latest
backup when it is created. Usage, variables and sizing:
[Backups → Kopiur](../../infrastructure/storage/backups.md#kopiur).

## nfs

[:simple-github: components/nfs](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/nfs){ .source-link }

A volume on the NAS for small, rebuildable app state. **It has no backups, and
deleting its PVC deletes the data.** When to use it, usage and variables:
[Storage → The nfs component](../../infrastructure/storage/index.md#the-nfs-component).

## postgres

[:simple-github: components/database/postgres](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/database/postgres){ .source-link }

A CloudNative-PG cluster per app, backed up to Garage and dumped nightly to the
NAS. Usage, variables and recovery:
[PostgreSQL](../../infrastructure/storage/postgres.md).
