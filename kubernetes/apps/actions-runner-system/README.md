# actions-runner-system

GitHub's [Actions Runner Controller](https://github.com/actions/actions-runner-controller) (ARC) and the repo's one self-hosted runner scale set, `home-lab`. It's a general-purpose runner: CI jobs on it can use `kubectl`, `flux` and `talosctl` against this cluster.

## Apps

| App                         | What it does                                                                           | Notes                                                                  |
| --------------------------- | -------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- |
| `actions-runner-controller` | ARC controller (`gha-runner-scale-set-controller` chart)                               | Installs the ARC CRDs; they aren't in the bootstrap CRD phase          |
| `actions-runner-home-lab`   | The `home-lab` runner scale set (`gha-runner-scale-set` chart)                         | `dependsOn` the controller for those CRDs; scales to zero between jobs |
| `workflow-dispatch`         | CronJobs that start Renovate, Yanked Images and Label Sync through `workflow_dispatch` | GitHub creates only a few of their scheduled runs; see below           |

## How it fits together

- **Which workflows use it.** Image Pull always runs on `home-lab`, since it needs `talosctl`. Labeler and Label Sync run on `${{ vars.RUNNER || 'home-lab' }}`, so they can be moved to GitHub-hosted runners while the cluster is down (see Operating). Renovate always runs GitHub-hosted.
- **GitHub auth.** The scale set registers as the GitHub App **QNimbus actions runner** (App ID 1660348), owned by `qnimbus` and used for nothing else. Don't delete it: every runner registration goes through it, so Image Pull, and Labeler and Label Sync while `RUNNER` is unset, would stop running. Renaming it is harmless, since ARC uses only the App ID and key. The 1Password item `actions-runner` holds `APP_ID`, `INSTALLATION_ID` and `PRIVATE_KEY`, which [externalsecret.yaml](./actions-runner-controller/runners/home-lab/externalsecret.yaml) maps onto the key names ARC expects.
- **Jobs** run in Kubernetes container mode: each runner gets a work-volume PVC on `openebs-hostpath`.
- **Talos access** needs no talosconfig in 1Password. The `talos.dev` ServiceAccount in [talos-serviceaccount.yaml](./actions-runner-controller/runners/home-lab/talos-serviceaccount.yaml) makes Talos mint a Secret `home-lab` with a client certificate for role `os:admin`, mounted at `/var/run/secrets/talos.dev`. Talos only does this because `KubeTalosAPIAccessConfig` in [controlplane.yaml.j2](../../talos/controlplane.yaml.j2) allows this namespace and role. `os:admin` is requested because no narrower Talos role is known to cover image pulls.
- **`NODE` is the pod's own host IP**, so `talosctl` targets whichever node the runner landed on. Any node will do: Spegel shares a pulled layer peer-to-peer, so the other nodes fetch it from that one when they need it.

## workflow-dispatch

GitHub throttles the `schedule` trigger for this repository: Renovate's hourly cron gets 1–3 runs a day, and the daily Label Sync starts hours late. A manual start (`workflow_dispatch`) isn't throttled, so three CronJobs start the workflows from the cluster at their cron times: Renovate at :50 every hour, Yanked Images at :17 every 2 hours, Label Sync at 00:10, all UTC. Each runs one `curl` POST to the workflow's `dispatches` endpoint on `main`.

- **The workflows keep their own `schedule:`** as a fallback while the cluster is down. When both fire, Renovate's run waits for the other (its concurrency queues instead of cancelling); the other two just run twice.
- **Token:** a fine-grained personal access token limited to this repository, with only Actions: read and write. It's in the 1Password item `workflow-dispatch`, field `TOKEN`. Stolen, it can start, cancel and disable workflows, but not push, merge or read Actions secrets. When it expires the jobs fail with `401`: create a new one with the same settings, update the item, and run `just k8s sync-es actions-runner-system workflow-dispatch`.
- **The field name is case-sensitive:** the Secret needs the key `WORKFLOW_DISPATCH_TOKEN`, so the 1Password field must be `TOKEN`, not `token`. `op read` matches either, so a test with it doesn't catch this.
- **A job that hasn't finished after 10 minutes fails** (`activeDeadlineSeconds`), and `KubeJobFailed` fires 15 minutes later. Without the deadline, a pod that can't start (a missing Secret key) waits forever, and `concurrencyPolicy: Forbid` then skips every later run of that CronJob without an alert. The alert stays until the failed Job is replaced by a later failure or deleted: `kubectl -n actions-runner-system delete job <name>`.
- **Runs show you as the actor**, because the token is yours.
- **Egress:** `workflow-dispatch-egress` allows only CoreDNS and `api.github.com:443`. See [network policies](../../../docs/content/infrastructure/networking/network-policies.md).

## Operating

```bash
just github runner            # show where RUNNER-aware workflows run
just github runner-hosted     # move them to GitHub-hosted runners (cluster down)
just github runner-cluster    # back to the in-cluster runner
```

## Gotchas

- **The runner is cluster-admin, on purpose** ([rbac.yaml](./actions-runner-controller/runners/home-lab/rbac.yaml)). One general-purpose runner replaced a split into scoped runners on 2026-09-06, for simplicity. The cost: Image Pull triggers on `pull_request` and runs here, so a bug in a workflow, or a leaked bot-App key, gets full cluster-admin.
- **Talos access only works when the runner pod lands on a control-plane node.** Talos accepts `KubeTalosAPIAccessConfig` on control planes only, so the runner template's `nodeSelector` keeps runner pods on control planes. Don't drop it: a job on a worker can't reach the Talos API. See [the Talos README](../../talos/README.md).
- The controller's ServiceAccount name is fixed (`serviceAccount.name`) because the scale set refers to it by name in `controllerServiceAccount`. Rename both or neither.
- The two charts must stay on the same version. Renovate bumps them together (the `actions-runner-controller` group in [.renovaterc.json5](../../../.renovaterc.json5)).
- **The `home-lab` HelmRelease `dependsOn` the controller's HelmRelease, to order the two upgrades.** The controller deletes any `AutoscalingRunnerSet` whose version differs from its own, so the scale set must upgrade after the controller has finished. The Kustomization `dependsOn` can't do that: a chart bump only changes the `OCIRepository`, so its health check sees a HelmRelease that is still Ready from the old version and passes at once. helm-controller marks a release not Ready as soon as it starts an upgrade, which is what holds the scale set back. This is runtime ordering, an exception to [flux-kustomization](../../../docs/content/reference/conventions/flux-kustomization.md).
- **A failed `home-lab` upgrade after an ARC bump usually repairs itself.** The ordering above isn't airtight. When the upgrades overlap anyway, the runner set is deleted mid-upgrade, the upgrade times out (`AutoscalingRunnerSet ... status: 'NotFound'`), the rollback to the old version fails the same way, and the retry then succeeds: about 30 minutes without runners, as on 2026-10-05. If it doesn't recover, `just k8s sync-hr actions-runner-system home-lab`.
