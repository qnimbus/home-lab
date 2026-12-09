---
description: The rules every manifest and change in the repository follows, for people and agents alike
icon: material/format-list-checks
---

# Conventions

The rules a change in this repository follows, one page per topic. They are written for people and for agents at once: [`AGENTS.md`](https://github.com/qnimbus/home-lab/blob/main/AGENTS.md) imports each page with an `@` line, so Claude Code reads them at the start of every session, and Claude Review checks pull requests against them.

- [YAML key order](sorting.md): the order of keys in every YAML file, and where the add-app templates differ.
- [Flux Kustomizations](flux-kustomization.md): when a Flux Kustomization gets `dependsOn`, and the fields it leaves out.
- [Helm chart sources](helm-sources.md): where a chart's `OCIRepository` lives and which registry to prefer.
- [Helm CRDs](helm-crds.md): how releases install CRDs, `keep`, and one release per CRD.
- [Helm values](helm-values.md): values hold only what differs from the chart's defaults.
- [ExternalSecrets](external-secrets.md): reading 1Password through the `onepassword` store, and naming its items.
- [Renovate](renovate.md): built-in managers first; where a `# renovate:` comment belongs.
- [mise tools](mise.md): backends without plugins, and the dependency locks.
- [YAML schemas](yaml-schemas.md): the `yaml-language-server` line on every manifest.
- [DNS naming](dns-naming.md): which zone a new hostname goes under.
- [Timezones](timezones.md): UTC by default, and when an app gets local time.
- [Gateway login](gateway-login.md): a Pocket ID login at the gateway for a UI without one of its own.

## Writing one

- **Every word is read in every agent session.** Keep a page to the rules and the reason for each, with the example that settles a doubt. Background and history go on the page of what the rule is about.
- **An agent sees the page as Markdown, not the rendered site.** Links still work for it as paths, but an admonition or a tab is only syntax to it. Plain headings, lists and code blocks read the same both ways.
- **A new page** goes in the list above, in the `nav` of `docs/zensical.toml`, and as an `@docs/content/reference/conventions/<page>.md` line in `AGENTS.md`.
