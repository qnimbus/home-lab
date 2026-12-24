---
description: Remove an app from the cluster or the NAS without losing data by accident or leaving objects behind
---

# Retiring an App

Remove an app for good. Removing it from Git is the whole removal: Flux or
doco-cd deletes what it deployed. What needs thought is the data, which goes
with it, and what lives outside the cluster, which doesn't.

To move or rename an app instead, keeping its data, see
[Renaming an app](../../infrastructure/storage/postgres.md#renaming-an-app).

## In the cluster

1. **Decide what to keep.** Removing the app's Flux Kustomization deletes
   everything it applied and waits until it is gone (`deletionPolicy:
   WaitForTermination`), whatever `prune` says:
    - **Its kopiur volume** is deleted. The backups on the NAS stay.
    - **Its Postgres cluster** is deleted with its volumes. The base backups
      on Garage and the dumps on the NAS stay, but nothing prunes them any
      more. To keep a copy outside them:
      `just k8s database dump <namespace> <app>`.
    - **Its Dragonfly** is lost, which is fine: it holds nothing that must be
      kept.
2. **Check the chart's CRDs.** Deleting a HelmRelease uninstalls the chart,
   and Helm deletes the CRDs it templates, with every object of those kinds,
   unless they carry `helm.sh/resource-policy: keep`. Run the pre-move check
   in the
   [`helm-crds`](https://github.com/qnimbus/home-lab/blob/main/.agents/skills/helm-crds/SKILL.md)
   skill first.
3. **Remove it from Git:** delete `kubernetes/apps/<namespace>/<app>/` and
   its line in `kubernetes/apps/<namespace>/kustomization.yaml`.
4. **Update the docs:** `just docs apps` drops its row from
   [Applications](../../platforms/kubernetes/applications.md). Remove it from
   [App Notes](../../platforms/kubernetes/app-notes.md), the namespace's
   README, [Network policies](../../infrastructure/networking/network-policies.md)
   and [Alerting](../alerting/index.md) where it is named.
5. **Validate and merge.** `kustomize build kubernetes/apps/<namespace>` must
   still render.
6. **Clean up outside the cluster:**
    - its Pocket ID client, if it had a login;
    - its 1Password item, if nothing else reads it
      (`grep -rn "key: <item>" kubernetes docker`);
    - its kopia snapshots, which stay in the repository: delete them in the
      Kopia UI (see [Backups](../../infrastructure/storage/backups.md#the-kopia-ui));
    - its folder in Garage's `cnpg` bucket and in `/mnt/tank/Backup/Database`
      on the NAS, once its last dump isn't needed.
7. **Delete CRDs left behind,** if the chart had any without `keep`, only once
   no objects of them remain: see the `helm-crds` skill.

DNS records go by themselves: external-dns deletes the records of a route it
no longer sees.

## On the NAS

1. **Back up what the stack keeps on a dataset**, if it is needed later.
2. **Delete `docker/nas/NN-<app>/`**, and its entries in `external_secrets`
   in `docker/nas/.doco-cd.yaml`.
3. **Remove its section** from [Docker](../../platforms/docker/index.md).
4. **Merge.** doco-cd deletes a stack whose directory is gone, and dexd
   removes its DNS record with the container.
5. **Clean up by hand**: its dataset in TrueNAS, any named volume left
   behind (`sudo docker volume ls` on the NAS), and its 1Password item.

## Common mistakes

- **Removing the component from a Kustomization to "detach" a volume.** Flux
  prunes the volume.
- **Deleting a HelmRelease whose chart templates CRDs** without `keep`: every
  object of those kinds goes with it.
- **Retiring an app that another one `dependsOn`.** The dependant stops
  reconciling. `grep -rn "name: <app>" kubernetes/apps --include=ks.yaml`
  finds them.
- **Deleting the Garage folder or the dumps first.** Do it last, when the app
  is gone and nobody wants it back.
