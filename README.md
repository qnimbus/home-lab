<div align="center">

<a href="https://docs.clustrs.dev">
  <img src=".github/assets/qnimbus-logo.png" alt="QNimbus" width="300">
</a>

# HOME LAB

_Declarative home infrastructure managed with Talos, Kubernetes, Flux, Ansible, and GitHub Actions_

[![Talos](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Ftalos_version%3Fformat%3Dshields&style=for-the-badge&logo=talos&logoColor=white&color=blue&label=talos)](https://talos.dev)
[![Kubernetes](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fkubernetes_version%3Fformat%3Dshields&style=for-the-badge&logo=kubernetes&logoColor=white&color=blue&label=k8s)](https://kubernetes.io)
[![Flux](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fflux_version%3Fformat%3Dshields&style=for-the-badge&logo=flux&logoColor=white&color=blue&label=flux)](https://fluxcd.io)
[![Renovate](https://img.shields.io/github/actions/workflow/status/qnimbus/home-lab/renovate.yaml?branch=main&label=renovate&logo=renovate&logoColor=white&style=for-the-badge&color=blue)](https://github.com/qnimbus/home-lab/actions/workflows/renovate.yaml)
[![Validation](https://img.shields.io/github/actions/workflow/status/qnimbus/home-lab/validate.yaml?branch=main&label=validation&logo=githubactions&logoColor=white&style=for-the-badge&color=blue)](https://github.com/qnimbus/home-lab/actions/workflows/validate.yaml)

[![Age-Days](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_age_days%3Fformat%3Dshields&style=for-the-badge&label=Age)](https://github.com/home-operations/kromgo)
[![Uptime-Days](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_uptime_days%3Fformat%3Dshields&style=for-the-badge&label=Uptime)](https://github.com/home-operations/kromgo)
[![Node-Count](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_node_count%3Fformat%3Dshields&style=for-the-badge&label=Nodes)](https://github.com/home-operations/kromgo)
[![Pod-Count](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_pod_count%3Fformat%3Dshields&style=for-the-badge&label=Pods)](https://github.com/home-operations/kromgo)
[![CPU-Usage](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_cpu_usage%3Fformat%3Dshields&style=for-the-badge&label=CPU)](https://github.com/home-operations/kromgo)
[![Memory-Usage](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_memory_usage%3Fformat%3Dshields&style=for-the-badge&label=MEM)](https://github.com/home-operations/kromgo)
[![Power](https://img.shields.io/endpoint?url=https%3A%2F%2Fstats.clustrs.dev%2Fbadges%2Fcluster_power_usage%3Fformat%3Dshields&style=for-the-badge&label=PWR)](https://github.com/home-operations/kromgo)
![Alerts](https://stats.clustrs.dev/badges/cluster_alert_count)

</div>

---

## 💡 Overview

This repository contains the declarative configuration for my home infrastructure. It is what happens when someone who only wanted to watch a film on the couch discovers GitOps.

It is intentionally a little over-engineered (for "a little", read "five nodes, a Ceph cluster and an AI code reviewer"): the goal is not merely to run a few services, but to make the infrastructure **repeatable, reviewable, recoverable, and largely self-managing** — so that when I break it, I can at least break it the same way twice.

The repository currently manages two complementary platforms:

- a **bare-metal Talos Linux Kubernetes cluster**, managed through Flux GitOps;
- a **TrueNAS host running Docker Compose workloads**, deployed through `doco-cd` and Ansible.

The guiding principle is simple:

> **If infrastructure or configuration matters, it belongs in Git.**

Manual intervention is sometimes necessary, but it should be the exception — and whenever practical, the resulting state should be captured back in the repository. "I'll remember what I changed" has a 100% failure rate around here.

---

## 📚 Documentation

Everything else is on **[docs.clustrs.dev](https://docs.clustrs.dev)**:

| Section                                                                  | What's there                                                                                                                    |
| ------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------- |
| [Architecture](https://docs.clustrs.dev/infrastructure/architecture/)    | How the cluster, the NAS and this repository fit together, the core components and the repository layout                        |
| [GitOps](https://docs.clustrs.dev/infrastructure/architecture/gitops/)   | How a commit becomes running state: Flux, doco-cd, Renovate and the checks on a pull request                                    |
| [Secrets](https://docs.clustrs.dev/infrastructure/architecture/secrets/) | How 1Password feeds the cluster, the NAS, the workstation and GitHub Actions                                                    |
| [Hardware](https://docs.clustrs.dev/infrastructure/hardware/)            | The five Talos nodes, the NAS, the network gear and power                                                                       |
| [Platforms](https://docs.clustrs.dev/platforms/)                         | Talos, the Kubernetes app layout, every app, and the Docker stacks on the NAS                                                   |
| [Operations](https://docs.clustrs.dev/operations/)                       | Runbooks ([bootstrap](https://docs.clustrs.dev/operations/runbooks/bootstrap/) included), alerting, troubleshooting and history |
| [Reference](https://docs.clustrs.dev/reference/just-recipes/)            | Every `just` recipe, the tooling and validation, and the repository's conventions                                               |

To get started on a workstation: install [mise](https://mise.jdx.dev), run `mise install` here, sign in to the 1Password CLI, and run `just` to see the recipes. The [Bootstrap](https://docs.clustrs.dev/operations/runbooks/bootstrap/) runbook takes it from there.

---

## 🙏 Gratitude and Thanks

This repository is heavily influenced by the broader home-lab and Kubernetes community.

In particular, projects and repositories from the [home-operations](https://github.com/home-operations) community have been an important source of ideas around Flux, Kubernetes application structure, automation and repository conventions.

The [onedr0p/cluster-template](https://github.com/onedr0p/cluster-template) ecosystem and the many public Kubernetes-at-home repositories have also been valuable references.

A special thanks goes to everyone maintaining the open-source projects this infrastructure depends upon — Talos, Kubernetes, Flux, Cilium, Rook, Ceph, Renovate, Ansible, mise and the many Helm chart and Kubernetes projects underneath them.

And, naturally, thanks to [bykaj/home-ops](https://github.com/bykaj/home-ops) for providing the structural inspiration for this README — and for describing my bash scripts as "more engineered than a Swiss watch". I have chosen to take that as a compliment.

---

## 🔒 License

See [LICENSE](./LICENSE). **TL;DR**: if it breaks, you get to keep both pieces.
