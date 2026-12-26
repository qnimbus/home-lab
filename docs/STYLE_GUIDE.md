# Writing for clustrs.dev

Write for the person returning to the lab six months from now and the visitor deciding whether a design would work at home. Assume familiarity with Linux, networking, Kubernetes and GitOps. Spend words on what makes this installation worth understanding.

**A reader should be able to stop after the opening and still have the right mental model.** Someone about to make a change should also be able to find the prerequisites, consequences and checks without guessing which panel to open.

## Less is more

Be concise, clear and to the point. Every sentence must help the reader understand or do something; if it doesn't, delete it.

- Say it once, in the plainest words that stay exact.
- Delete fluff rather than hiding it in a collapsed panel.
- Never cut a condition, warning or step to save space. Shorter is only better when nothing the reader needs is lost.
- When adding text, check what it makes redundant.

## Start with the reader's question

Before editing, finish the sentence “I came here to find out …”. Use the answer to choose the opening and the order of the page.

| Page            | Lead with                                           | Then show                                           |
| --------------- | --------------------------------------------------- | --------------------------------------------------- |
| Architecture    | What connects to what and why it matters            | Boundaries, dependencies and trade-offs             |
| App note        | The local behaviour a manifest alone cannot explain | Exceptions and links to shared components           |
| Procedure       | The outcome, prerequisites and impact               | Ordered steps, success check and recovery           |
| Troubleshooting | The symptom and first safe diagnostic               | Expected results and the next step for each outcome |
| Reference       | The value or rule people need to look up            | Exceptions, examples and the source of truth        |

A short answer may be the whole section. Skip headings that would repeat it.

## Use progressive disclosure

Give readers a useful answer at each depth. Choose the lightest structure that works.

1. **Answer immediately.** Put the main fact and its most important consequence in the first few lines. Skip product histories and generic introductions.
2. **Explain the local design.** Use descriptive headings for the decisions, dependencies and exceptions most readers need. Keep the main reading path coherent with every optional panel closed.
3. **Offer optional depth.** Put a short diagnostic example, unusual edge case or historical detail next to the paragraph it explains. Give a detail block a specific title that predicts the answer.
4. **Link to the authoritative source.** Move reusable explanations to their existing topic page. Link to manifests for exact configuration and upstream manuals for general behaviour.

These are editorial choices, not four required sections. A link can follow the opening directly.

### Decide where a detail belongs

| Ask in order                                                           | Action                                            |
| ---------------------------------------------------------------------- | ------------------------------------------------- |
| Would publishing this expose sensitive information?                    | Omit or sanitise it before deciding on placement. |
| Could missing it cause harm, a failed operation or a false conclusion? | Keep it visible before the relevant step.         |
| Does it answer the main question?                                      | Put it in the opening or main text.               |
| Will someone need to link to it or find it during an incident?         | Give it a searchable heading and a stable anchor. |
| Is the explanation shared or likely to change independently?           | Link to its canonical home.                       |
| Is it useful only to a few readers at this exact point?                | Consider one collapsed detail block.              |
| Would removing it change anything the reader understands or does?      | If no, delete it.                                 |

Never collapse prerequisites, deployment triggers, destructive effects, essential commands, recovery steps or success criteria. A collapsed section is public. Moving text into one does nothing to protect it.

### Worked example — GitOps

Imagine a draft that opens with a definition of GitOps and a history of reconciliation, then mentions deployment in the third paragraph. A maintainer needs the deployment consequence first.

A possible opening for `infrastructure/architecture/gitops.md` follows. The final block is optional and illustrates the site's Markdown syntax.

```markdown
# GitOps

A change to a managed workload on `main` triggers deployment.
Flux reconciles `kubernetes/` on the cluster. On the NAS,
doco-cd reconciles `docker/nas/`.

## Which system handles my change?

Look at the path in the diff. If a change touches both trees,
check both systems before declaring the deployment complete.

??? note "Why can Git and the running workload briefly differ?"
A commit records the desired configuration. Each reconciler
still has to observe and apply the change. A successful merge
alone does not confirm that the workload is healthy.
```

The opening carries the deployment consequence. The heading gives a returning operator a place to land. The panel explains timing for curious readers. If the page already explains reconciliation elsewhere, cut the panel. If the page is a deployment procedure, put the actual health checks in the visible steps.

## Keep the prose economical

- Use plain English, active verbs and the site's existing spelling. Keep official product names and literal identifiers intact.
- Name the actor. “Flux applies the change” tells readers where to investigate. “The change is applied” leaves that open.
- Prefer headings such as “How a backup reaches storage” over “Additional information”. Keep existing anchors working when headings change.
- Explain a decision only when its rationale is documented. Describe observable behaviour when the reason is unknown.
- Give each paragraph one job. Remove introductions that announce the next heading, closing summaries that repeat a short page and claims such as “robust” or “seamless” without evidence.
- Keep the occasional dry aside if it helps the reader. Use direct language for warnings and recovery.
- Preserve exact conditions. “Only after the database is ready” carries more information than “after startup”. Never trade a condition, exception or unit for a shorter sentence.

## Give each explanation one home

Follow the repository's current conventions in `CLAUDE.md` and `AGENTS.md`.

- Keep namespace-specific exceptions in App Notes. Use the existing Infrastructure or topic page for a shared design. Keep a short pointer where readers will look first. Avoid a new page for every app, namespace or component.
- Keep application Purpose cells short and specific. Leave generated columns to the generator. Recipe descriptions live with the recipes. Flag needed source changes during documentation-only reviews.
- Define unfamiliar terms in the glossary. Make the first sentence useful as a standalone tooltip. Regenerate the shared abbreviations with `just docs glossary` after approved glossary edits. Never edit generated abbreviations by hand.
- Link between site pages with relative Markdown paths. Use full GitHub URLs for repository files outside the content tree. Give links meaningful names. Link to a specific upstream topic when it answers the next question.
- Prefer a short excerpt that demonstrates a decision over a full manifest. Include versions, counts and timings only when they affect the reader's decision and can be verified.

## Publish only what readers need

Treat the site, Git history, review examples and this guide as public. Check what someone can infer by combining pages. A topology diagram, an endpoint table and a troubleshooting log can reveal more together than any one of them does alone.

- Explain component roles and trust boundaries. Omit unnecessary management addresses, exact access paths, account identifiers, backup locations and personal information.
- Never include credentials, tokens, private keys, recovery material or decrypted secrets. Report a suspected exposure privately by location and category only.
- Label illustrative examples. Use `app.example.com`, `192.0.2.10` and `2001:db8::10` consistently. Preserve relationships between example values without publishing the real mapping.
- Check link destinations and query strings, screenshots, image metadata, alt text, diagrams, logs, front matter, comments and included snippets. Prefer a short sanitised text example when a screenshot would expose unrelated details.
- A public source file still deserves a relevance check before linking. Never use a hidden navigation entry or a collapsed panel as access control.

## Format for the site

Use the extensions configured in `docs/zensical.toml`. Keep front matter, explicit IDs and branding intact. Section indexes carry a Material icon. Ordinary pages omit it.

- Use numbered steps for sequences, bullets for independent items and narrow tables for comparisons. Avoid horizontal scrolling for routine instructions.
- Use visible admonitions sparingly for consequences readers might miss. Indent nested Markdown and detail bodies by four spaces. Avoid nested disclosure panels.
- Use Mermaid when relationships or order are easier to understand visually. Explain the main takeaway in text. Verify labels in both themes and on a narrow screen.
- Keep code fences language-labelled. Separate commands from output. Show how to recognise success and what to do if a check fails.
- Keep automatic formatters away from `docs/content/`. Run `just docs build` from the repository root and inspect changed layouts in the rendered site.

## Visual checks

Check the rendered page at normal zoom on a phone-sized viewport and a desktop in both themes. Start with optional sections closed, then open them. Use the same criteria for manual review and Playwright.

- **Tables** — Headers stay aligned with their values. Long identifiers remain legible. Readers can compare the important columns without losing the row label. If a wide reference table must scroll, keep scrolling inside the table and ensure the last column is reachable. Split the table if routine comparisons become awkward.
- **Mermaid** — The diagram renders without raw source or error text. Labels fit inside nodes, arrowheads are visible and paths are easy to trace. Check contrast after switching themes. If the diagram only fits by shrinking text, try a top-down layout or split it into smaller diagrams. State the main relationship in nearby prose.
- **Progressive disclosure** — A closed panel has a descriptive title. Keyboard users can reach and toggle it with a visible focus indicator. On first expansion, diagrams and tables fit their container without a reload. The main procedure still makes sense with every panel closed.
- **Page layout** — No horizontal scrolling of the entire page. Headings reached by direct links clear the sticky header. Navigation and sidebars leave the reading column usable. Text, links and code remain distinguishable in either theme.

## Final reading test

1. **Skim** the title, opening and headings. Can you tell what this page answers and where to go next?
2. **Close** every optional panel. Can you still understand the design or follow the main procedure safely?
3. **Open** each panel. Does its title predict something useful that the main text has not already said?
4. **Follow** the links. Can you verify the claim without hunting through a directory or reading a second copy?
5. **Read as a stranger.** Which details help you learn, and which only reveal how to reach or identify the environment?

If the page passes, stop editing.
