---
description: The rules every manifest and change in the repository follows, for people and agents alike
icon: material/format-list-checks
---

# Conventions

The rules a change in this repository follows, one page per topic. They are written for people and for agents at once: Claude Code loads a page once a session reads or edits a file it covers, and the two that apply to any change, DNS naming and timezones, in every session. Claude Review checks every pull request against all of them.

- [YAML key order](sorting.md): the order of keys in every YAML file, and where the add-app templates differ.
- [Flux Kustomizations](flux-kustomization.md): when a Flux Kustomization gets `dependsOn`, and the fields it leaves out.
- [Helm chart sources](helm-sources.md): where a chart's `OCIRepository` lives and which registry to prefer.
- [Helm CRDs](helm-crds.md): how releases install CRDs, `keep`, and one release per CRD.
- [Helm values](helm-values.md): values hold only what differs from the chart's defaults.
- [ExternalSecrets](external-secrets.md): reading 1Password through the `onepassword` store, naming its items, and tagging the ones a `PushSecret` writes.
- [Renovate](renovate.md): built-in managers first; where a `# renovate:` comment belongs.
- [mise tools](mise.md): backends without plugins, and why the lockfile stays at format 1.
- [YAML schemas](yaml-schemas.md): the `yaml-language-server` line on every manifest.
- [DNS naming](dns-naming.md): which zone a new hostname goes under.
- [Timezones](timezones.md): UTC by default, and when an app gets local time.
- [Gateway login](gateway-login.md): a Pocket ID login at the gateway for a UI without one of its own.

## Writing one

- **Every word is read by every agent session that touches the page's files.** Keep a page to the rules and the reason for each, with the example that settles a doubt. Background and history go on the page of what the rule is about.
- **An agent sees the page as Markdown, not the rendered site.** Links still work for it as paths, but an admonition or a tab is only syntax to it. Plain headings, lists and code blocks read the same both ways.
- **A new page** goes in the list above, in the `nav` of `docs/zensical.toml`, and in the list in `AGENTS.md`.
- **It loads through `.claude/rules/`.** Give it `paths:` globs in its front matter, for the files its rules are about, and a symlink to it, `.claude/rules/<page>.md` → `../../docs/content/reference/conventions/<page>.md`. Claude Code then loads it once a session reads or edits a matching file. Don't use a stub that `@`-imports the page instead: an import loads at session start even inside a path-scoped rule. A page with no files of its own is an `@` line in `AGENTS.md` instead and loads in every session, as DNS naming and timezones do.
