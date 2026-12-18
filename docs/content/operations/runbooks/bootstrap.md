---
description: Set up a workstation, bring the cluster or the NAS up from nothing, and renew the cluster's admin credentials
---

# Bootstrap

Four procedures: setting up a workstation, bringing up the cluster, bringing
up the NAS, and renewing the cluster's admin credentials before they expire.
Every `just bootstrap` stage is safe to run again: if one fails, fix the cause
and run the same command again.

The details are in
[`bootstrap/README.md`](https://github.com/qnimbus/home-lab/blob/main/bootstrap/README.md)
and the READMEs it links. The recipes are on [Just recipes](../../reference/just-recipes.md).

## Before you start

1. **Tools:** install [mise](https://mise.jdx.dev), activate it in your shell,
   and run `mise install` in the repository. Its hook also installs the
   Ansible collections.
2. **1Password:** sign in to `op`. It needs the vaults `homelab` (app and
   bootstrap secrets) and `homelab-restricted` (the cluster's certificate
   authorities and admin credentials; see [Secrets](../../infrastructure/architecture/secrets.md)).

## A new workstation

1. Fetch the admin credentials:

    ```bash
    just bootstrap restore-configs
    ```

    This writes `kubeconfig` and `talosconfig` at the repository root, where
    mise points `KUBECONFIG` and `TALOSCONFIG`. It needs no cluster access.

2. Check that they work:

    ```bash
    talosctl version --short
    kubectl get nodes
    ```

If the copy in 1Password is gone or has expired, mint new ones instead; see
[Renewing the admin credentials](#renewing-the-admin-credentials).

## The cluster

1. **Install Talos on every node** and leave it in maintenance mode.
   `just talos download-image <version>` fetches the ISO with the cluster's
   schematic; the version is in
   [`kubernetes/talos/version.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/version.yaml).
2. **Get a talosconfig** at the repository root: `just bootstrap
   restore-configs`, or `just talos gen-talosconfig` if there is no copy. Its
   `nodes` must list every node: bootstrap applies the Talos config to the
   nodes it lists and nothing else. Check with `talosctl config info`.
3. **Bring the cluster up:**

    ```bash
    just bootstrap cluster
    ```

    It applies each node's Talos config, bootstraps etcd and Kubernetes,
    fetches the kubeconfig, applies the bootstrap Secrets and CRDs, installs
    the releases Flux needs to take over (Cilium to `flux-instance`), and
    stores `kubeconfig` and `talosconfig` in 1Password.

4. **Set the expiry alert again.** Storing the files removes the alert in
   1Password: open the item `cluster` in `homelab-restricted` and set the
   alert on `next expiry`, 60 days before.
5. **Let Flux take over.** It reconciles the rest of `kubernetes/apps` on its
   own. Databases built on the `postgres` component recover from their
   backups as Flux creates them; app volumes are refilled from their kopiur
   backups (see [Restoring a volume](restoring-a-volume.md)).
6. **Run the [health check](health-check.md)** once every Kustomization is
   Ready.

## The NAS

1. Check that you can reach it: `ssh truenas_admin@nas.lan.home.vwn.io`.
2. Deploy doco-cd:

    ```bash
    just bootstrap nas
    ```

    It writes doco-cd's secret files on the host, creates the `apps` network
    and starts doco-cd, which then deploys every stack under `docker/nas/`
    from `main`.

3. Check it:

    ```bash
    ssh truenas_admin@nas.lan.home.vwn.io "sudo docker inspect --format '{{.State.Health.Status}}' doco-cd"
    just docker containers
    ```

## Renewing the admin credentials

The client certificates in `talosconfig` and `kubeconfig` are valid for a year.
1Password warns 60 days before the earlier one expires, through the alert on
`next expiry` in `homelab-restricted/cluster`. Then:

1. Mint a new talosconfig:

    ```bash
    just talos gen-talosconfig
    ```

    It builds one from the cluster's certificate authority in 1Password, so
    it also works when every copy is lost or expired.

2. Fetch a new kubeconfig with it:

    ```bash
    just talos gen-kubeconfig
    ```

3. **Set the expiry alert again** on `next expiry`, 60 days before.

Each recipe checks the new file against the cluster before it replaces the
old one, and asks before keeping one the cluster rejects. Both then store
the file in 1Password. An old certificate can't be revoked: it keeps working
until it expires.

## Common mistakes

- **Skipping the expiry alert.** Every change to the `cluster` item removes
  it, and nothing else warns before the certificates expire. The recipes say
  so when they remove it.
- **A talosconfig whose `nodes` lists only the control plane.** The
  cluster's nodes stage then configures only those. A talosconfig from
  `gen-talosconfig` lists every node under `kubernetes/talos/nodes/`.
- **Running `talosctl gen secrets` against a live cluster.** It makes new
  certificate authorities, and with them a different cluster. The ones in
  1Password are the cluster's own.
- **Merging a doco-cd change that needs a new secret file before running
  `just bootstrap nas`.** The new container reads its secret files when it
  starts, right after the merge.
