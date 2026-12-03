---
description: The rules every manifest and change in the repository follows, for people and agents alike
---

# Conventions

The rules a change in this repository follows, one page per topic. They are written for people and for agents at once: [`AGENTS.md`](https://github.com/qnimbus/home-lab/blob/main/AGENTS.md) imports each page with an `@` line, so Claude Code reads them at the start of every session, and Claude Review checks pull requests against them.

- [ExternalSecrets](external-secrets.md): reading 1Password through the `onepassword` store, and naming its items.

The other conventions are still files in [`.agents/instructions/`](https://github.com/qnimbus/home-lab/tree/main/.agents/instructions), imported the same way, and move here one at a time.

## Writing one

- **Every word is read in every agent session.** Keep a page to the rules and the reason for each, with the example that settles a doubt. Background and history go on the page of what the rule is about.
- **An agent sees the page as Markdown, not the rendered site.** Links still work for it as paths, but an admonition or a tab is only syntax to it. Plain headings, lists and code blocks read the same both ways.
- **A new page** goes in the list above, in the `nav` of `docs/zensical.toml`, and as an `@docs/content/reference/conventions/<page>.md` line in `AGENTS.md`.
