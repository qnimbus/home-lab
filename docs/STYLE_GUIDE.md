# Writing for clustrs.dev

These rules apply to the docs site and the folder READMEs. Write for two readers: the person returning to the lab six months from now, and the visitor deciding whether a design would work at home. Assume they know Linux, networking, Kubernetes and GitOps. Some do not read English natively, and none can ask you what you meant.

**A reader must be able to stop after the opening and still have the right mental model.** Someone about to make a change must find the prerequisites, consequences and checks without guessing which panel to open.

## Less is more

Every sentence must help the reader understand or do something. If it does not, delete it.

- Say it once, in the plainest words that stay exact.
- Delete filler. Do not hide it in a collapsed panel.
- Never cut a condition, exception, unit, warning or step to save space.
- When you add text, check what it makes redundant.
- Cut introductions that announce the next heading and endings that repeat what the page just said.

## Start with the reader's question

Before you write, finish the sentence “I came here to find out …”. Also decide what the reader already knows. The answer sets the page type, the opening and the order.

| Page type       | Lead with                                           | Then show                                           |
| --------------- | --------------------------------------------------- | --------------------------------------------------- |
| Architecture    | What connects to what and why it matters            | Boundaries, dependencies and trade-offs             |
| App note        | The local behaviour a manifest alone cannot explain | Exceptions and links to shared components           |
| Procedure       | The outcome, prerequisites and impact               | Ordered steps, success check and recovery           |
| Troubleshooting | The symptom and first safe diagnostic               | Expected results and the next step for each outcome |
| Reference       | The value or rule people need to look up            | Exceptions, examples and the source of truth        |

Give each section one type. Do not bury steps in an explanation or argue a design inside a procedure. Link between them instead.

A short answer may be the whole section. Skip headings that would repeat it.

## Write only what you verified

A clear sentence that is wrong does more harm than a clumsy one.

- Check every command, path, parameter, default and behaviour against the manifests, the code, a test or the upstream documentation for the version in use. Never invent one.
- Separate what Git declares from what you observed on the running system.
- If you do not know, say so. Keep “may” and “usually” where they are true.
- Explain why only when the reason is documented. Otherwise describe what happens.
- Describe the current state. Dates, incidents, old names and past configurations belong in Operations → History or in Git.

## Write clear sentences

- Use active voice and name the actor. “Flux applies the change” tells the reader where to look. “The change is applied” does not.
- Address the reader as “you”. Start an instruction with its verb.
- Aim for at most 20 words in an instruction and 25 in a description. Split a longer sentence, but keep its conditions.
- Do not open a sentence with “Additionally”, “Furthermore” or “Moreover”.
- State what is true. Avoid “X, not Y” contrasts unless the reader is likely to assume Y.
- Use one term for one thing. Do not vary words for style.
- Make sure “it”, “this” and “that” can point to only one thing.
- Define an unfamiliar term or abbreviation before you rely on it.
- Give values and units instead of “fast”, “large” or “soon”.
- Use “must” for a requirement, “should” for a recommendation and “can” for an ability.
- Cut “simply”, “seamless”, “robust” and other words that promote without informing.
- Use British spelling, such as “behaviour”. Keep product names and literal identifiers as they are.
- An occasional dry aside is fine. Keep warnings and recovery steps direct.

| Instead of                                                    | Write                                                   |
| ------------------------------------------------------------- | ------------------------------------------------------- |
| The config should be updated and then it can be restarted.    | Edit `app.yaml`. Then restart the server.               |
| The secret might not sync properly, in which case check this. | If the Secret did not sync, check the `ExternalSecret`. |
| Backups are kept for a long time.                             | Backups are kept for 30 days.                           |

These two sentences from the [Secrets page](content/infrastructure/architecture/secrets.md) show the target. They name the actor, the condition and the consequence:

> **A failed lookup keeps the old value.** The `ExternalSecret` turns not Ready and the Secret stays as it was, so the app keeps running on the last value it got.

## Write procedures

- State the prerequisites and the impact before the first step.
- Use numbered steps with one action each.
- Put the condition first: “If the build fails, read the log.”
- Put a warning before the step it applies to.
- After a key step, show the expected result and what to do if it differs.
- Keep commands and their output in separate code blocks.

## Use progressive disclosure

Give readers a useful answer at each depth. Choose the lightest structure that works.

1. **Answer immediately.** Put the main fact and its most important consequence in the first few lines. Skip product histories and generic introductions.
2. **Explain the local design.** Give the decisions, dependencies and exceptions that most readers need their own headings.
3. **Offer optional depth.** Put an edge case or diagnostic example next to the paragraph it explains, in a detail block whose title predicts the answer.
4. **Link to the source.** Link to the shared explanation, the manifest or the upstream manual instead of copying it.

These are editorial choices, not four required sections.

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

Never collapse prerequisites, deployment triggers, destructive effects, essential commands, recovery steps or success criteria.

### Worked example

A draft opens with a definition of GitOps and mentions deployment in the third paragraph. A maintainer needs the deployment consequence first:

```markdown
# GitOps

A change to a managed workload on `main` triggers deployment.
Flux reconciles `kubernetes/` on the cluster. On the NAS,
doco-cd reconciles `docker/nas/`.

## Which system handles my change?

Look at the path in the diff. If a change touches both trees,
check both systems before you call the deployment complete.

??? note "Why can Git and the running workload differ for a while?"

    A commit records the desired configuration. Each reconciler
    still has to apply it. A merge alone does not show that the
    workload is healthy.
```

The opening carries the consequence, and the heading gives a returning operator a place to land. The panel serves curious readers, and the page works without it.

## Give each explanation one home

Follow the conventions in `CLAUDE.md` and `AGENTS.md`.

- Keep namespace-specific exceptions in App Notes, and a shared design on its Infrastructure or topic page. Leave a short pointer where readers look first. Do not add a page for every app, namespace or component.
- Keep application Purpose cells short. Leave generated columns to the generator. Recipe descriptions live with the recipes.
- Define terms in the glossary, with a first sentence that works alone as a tooltip. Then run `just docs glossary`. Never edit the generated abbreviations.
- Link between site pages with relative Markdown paths. Use full GitHub URLs for repository files outside `docs/content`. Give links meaningful names.
- Prefer a short excerpt that shows a decision over a full manifest. Include a version, count or timing only when it affects the reader's decision.

## Publish only what readers need

Treat the site, Git history, review examples and this guide as public. Check what someone can infer by combining pages: a topology diagram, an endpoint table and a troubleshooting log reveal more together than apart.

- Explain component roles and trust boundaries. Omit unnecessary management addresses, access paths, account identifiers, backup locations and personal information.
- Never include credentials, tokens, private keys, recovery material or decrypted secrets. Report a suspected exposure privately, by location and category only.
- Label illustrative examples. Use `app.example.com`, `192.0.2.10` and `2001:db8::10`, without revealing the real mapping.
- Check link query strings, screenshots, image metadata, alt text, diagrams, logs, front matter, comments and included snippets. Prefer sanitised text over a screenshot that shows unrelated details.
- A collapsed panel or a page hidden from the navigation is still public. A file being public already does not make it worth linking.

## Format for the site

Use the extensions configured in `docs/zensical.toml`. Keep front matter, explicit IDs and branding intact. Section indexes carry a Material icon; other pages do not.

- Write headings in sentence case below the page title. Make them descriptive: “How a backup reaches storage”, not “Additional information”. Keep existing anchors working.
- Put commands, code, paths and file names in code formatting. Give code fences a language.
- Use numbered lists for sequences, bullets for parallel items, narrow tables for comparisons and prose for connected reasoning.
- Use admonitions sparingly, for consequences readers might miss. Indent their bodies by four spaces. Do not nest detail blocks.
- Use Mermaid when a diagram shows relationships or order better than text. State its main point in the text too.
- Do not run automatic formatters on `docs/content/`.

## Visual checks

Run `just docs build`. Then check changed layouts on a phone-sized and a desktop viewport, at normal zoom, in both themes, with detail blocks closed and then open.

- **Tables:** headers align with their values and long identifiers stay legible. A wide table scrolls inside itself, up to the last column. Split a table that is awkward to compare.
- **Mermaid:** no raw source or error text. Labels fit their nodes, arrowheads show and paths are easy to trace. Change the layout or split the diagram rather than shrink its text.
- **Detail blocks:** they open by keyboard with a visible focus indicator. Their diagrams and tables fit on first opening.
- **Page:** the page itself never scrolls sideways. Linked headings clear the sticky header.

## Before you finish

Reread as a newcomer.

1. **Skim** the title, opening and headings. Can you tell what the page answers and where to go next?
2. **Close** every detail block. Can you still follow the design or the procedure safely?
3. **Reread** each sentence. Fix any that can mean two things.
4. **Verify** each command and claim against its source.
5. **Follow** the links. Does each one lead straight to what it promises?
6. **Read as a stranger.** Which details only reveal how to reach or identify the environment?

If the page passes, stop editing.
