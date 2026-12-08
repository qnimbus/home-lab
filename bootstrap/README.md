# Bootstrap

Takes freshly installed Talos nodes all the way to a fully self-managed Flux cluster, and provisions
the TrueNAS host with doco-cd, which then deploys the NAS's Compose stacks from `docker/nas/`.

More information per area:

- [Kubernetes Cluster](./kubernetes/)
- [Docker Applications](./docker/)

## Prerequisites

- The [Mise](https://mise.jdx.dev/) CLI
  [installed](https://mise.jdx.dev/getting-started.html#installing-mise-cli) on your workstation and
  [activated](https://mise.jdx.dev/getting-started.html#activate-mise) in your shell.
- Tools pinned in `.mise/config.toml` installed via `mise install` (its `postinstall` hook also
  installs the Ansible collections from `ansible/requirements.yaml`).
- A signed-in 1Password CLI (`op`) with access to the `homelab` and `homelab-restricted` vaults. Machine secrets never live in
  this repo; every `op://` reference in the Talos templates, bootstrap manifests and Ansible
  playbooks is resolved at apply time.
- For the cluster: a valid `talosconfig` at the repo root (mise points `TALOSCONFIG` there). On a
  new machine, `just bootstrap restore-configs` fetches it and the `kubeconfig` from the 1Password
  item `homelab-restricted/cluster`; `just talos gen-talosconfig` mints a new one if that copy is lost too.
  The justfile derives the controller endpoint and node list from `talosctl config info`, so
  nothing is hardcoded here.
- `just bootstrap cluster` ends by storing the new `kubeconfig` and `talosconfig` in that item
  (`just bootstrap store-configs`), with each client certificate's expiry date. Its `next expiry`
  date field holds the earlier of the two and carries the item's expiry alert (60 days before),
  which 1Password only lets you set in the app: `op` can neither set it nor keep it, so every
  `store-configs` run that changes the item removes it, and says so. Set it again then. Run
  `store-configs` again whenever either file is replaced.
- For the NAS: SSH access as `truenas_admin` to the host in `ansible/inventory.yaml`.

## Kubernetes API endpoint

The API endpoint (`https://10.60.0.2:6443`, `controlPlane.endpoint` in
`kubernetes/talos/cluster.yaml.j2`) is a Talos Layer2 VIP owned by the control plane nodes, so it
answers as soon as etcd and the apiserver are up — it does not depend on Cilium. Once Cilium runs,
the `kube-api` LoadBalancer Service (`kubernetes/apps/kube-system/cilium/config/service.yaml`) pins
the same IP for DNS (`kube-vip.cluster.vwn.io`) and is excluded from Cilium's L2 announcements so
the two never fight over ARP.
