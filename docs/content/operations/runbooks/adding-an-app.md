---
description: Deploy a new application to the cluster as a Flux Kustomization and an app-template HelmRelease
---

# Adding an app

The short version. The full one, with every file's template, is the
[`add-app`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/add-app/SKILL.md)
skill, which agents follow too. For an app that must run next to the storage,
or keep working while the cluster is down, see
[Adding a NAS app](adding-a-nas-app.md) instead.

## Reference apps

Copy the closest one instead of starting from nothing.

| App                                                                                              | Shows                                                                 |
| ------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------- |
| [`default/whoami`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/whoami)       | A minimal stateless app with a route                                  |
| [`default/homepage`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/homepage)   | Secrets from two 1Password items, config files via configMapGenerator |
| [`default/paperless`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/default/paperless) | Custom probes, a Dragonfly dependency, kopiur-backed persistence      |

## Steps

1. **Decide the basics:** the namespace, the image and its current tag, the
   port, whether it gets a route (`envoy-internal` or `envoy-external`),
   whether it keeps state, its secrets and what it depends on.
2. **Create the files** under `kubernetes/apps/<namespace>/<app>/`: `ks.yaml`
   and `app/{kustomization,ocirepository,helmrelease}.yaml`, plus
   `httproute.yaml` and `externalsecret.yaml` when needed.
3. **State?** Add the `kopiur/backup` component to `ks.yaml` and mount the
   `${APP}` PVC. Set `KOPIUR_MOVER_UID` and `KOPIUR_MOVER_GID` when the pod
   doesn't run as 1000. See [Components](../../platforms/kubernetes/components.md).
4. **A database?** Add the `postgres` or `dragonfly` component. A new Postgres
   database with no backup yet gets the `components.postgres/cnpg=init` label
   on its Flux Kustomization.
5. **Secrets?** Add an `externalsecret.yaml` reading the app's 1Password item,
   per [ExternalSecrets](../../reference/conventions/external-secrets.md). Use
   the item's real field names: a wrong one renders an empty value with no
   error.
6. **A UI without a login of its own?** Add a
   [gateway login](../../reference/conventions/gateway-login.md), and create
   the Pocket ID client before merging.
7. **A network policy?** Only for a pod in one of the classes on
   [Network policies](../../infrastructure/networking/network-policies.md).
8. **Enable it:** add `./<app>/ks.yaml` to
   `kubernetes/apps/<namespace>/kustomization.yaml`.
9. **Document it:** run `just docs apps` and replace the new row's `TODO` on
   [Applications](../../platforms/kubernetes/applications.md) with a one-line purpose.
   Add the app to its namespace's section of
   [App Notes](../../platforms/kubernetes/app-notes.md) or its README.
10. **Validate:**

    ```bash
    kustomize build kubernetes/apps/<namespace>/<app>/app
    yamllint --config-file .yamllint.yaml kubernetes/apps/<namespace>/<app>
    just docs apps --check
    ```

11. **Open a pull request.** konflate posts the rendered diff, and merging is
    the deploy. Run the [health check](health-check.md) once Flux has applied
    it.

## Common mistakes

- **`wait`, `timeout` or `commonMetadata` in `ks.yaml`.** `cluster-apps` sets
  the timeout, and `wait: true` belongs only on a Kustomization another one
  depends on and that has no `healthChecks`.
- **app-template's `route:` value.** A route is always its own
  `httproute.yaml`.
- **`readOnlyRootFilesystem: true` without a writable `/tmp`.** Mount an
  emptyDir.
- **No `reloader.stakater.com/auto`** on a controller whose pod reads a Secret
  or ConfigMap: a rotated secret then doesn't restart it.
- **Restating chart defaults.** See
  [Helm values](../../reference/conventions/helm-values.md).
