---
description: What this site covers and how it is kept up to date
icon: material/home
---

# Home Lab

<div align="center">
  <img
    src="assets/images/clustrs-universal.svg"
    alt="clustrs. — Infrastructure as Code"
    width="420"
  />
  <p>
    <em>One does not simply run a media server.</em>
  </p>
</div>

Documentation for the home-lab repository: a bare-metal Talos/Kubernetes
cluster managed by Flux, and Docker Compose stacks on a TrueNAS host managed by
doco-cd.

This site is the home for the repository's documentation, and the folder
READMEs are moving into it one at a time. Until a folder has moved, its
`README.md` in the repository is still the reference; a moved folder's README
is a short pointer to its page here.

- [Network policies](infrastructure/networking/network-policies.md): which pods
  may reach what, and how to write and test a policy.
- [Kubernetes](platforms/kubernetes/index.md): how the cluster is laid out and deployed.
- [Applications](platforms/kubernetes/applications.md): every app Flux deploys, with how
  it is exposed and which components it uses.
- [App Notes](platforms/kubernetes/app-notes.md): per-app settings and gotchas the
  manifests don't show.
- [AI](platforms/kubernetes/ai.md): the LiteLLM gateway, its models, keys and
  MCP servers, and the Hermes agent.
- [Docker](platforms/docker/index.md): the Compose stacks on the NAS, deployed
  by doco-cd.
- [Operations](operations/index.md): runbooks, alerting, troubleshooting and
  the history of incidents and migrations.
- [Just recipes](reference/just-recipes.md): every operational command, by
  module, generated from the justfiles.

The pages live in
[`docs/content/`](https://github.com/qnimbus/home-lab/tree/main/docs/content)
and change in the same pull request as the manifests they describe.
