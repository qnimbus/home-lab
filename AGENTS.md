@docs/content/reference/conventions/sorting.md
@docs/content/reference/conventions/flux-kustomization.md
@docs/content/reference/conventions/helm-sources.md
@docs/content/reference/conventions/helm-crds.md
@docs/content/reference/conventions/helm-values.md
@docs/content/reference/conventions/external-secrets.md
@docs/content/reference/conventions/renovate.md
@docs/content/reference/conventions/mise.md
@docs/content/reference/conventions/yaml-schemas.md
@docs/content/reference/conventions/dns-naming.md
@docs/content/reference/conventions/timezones.md
@docs/content/reference/conventions/gateway-login.md

Reusable task skills (add-app, tidy-folder, ...) live in `.agents/skills/`; Claude Code discovers them through the `.claude/skills` symlink.

When a recurring pattern, inconsistency, or divergence from a reference repo (e.g. bykaj/home-ops) comes up during work, flag it and propose whether it should be captured as a documented convention (or explicitly rejected) rather than left implicit.

## Git workflow

- **Start every new task in a new Claude Code worktree** (`.claude/worktrees/<name>`, on its own branch: the `EnterWorktree` tool, or `claude --worktree <name>`). This goes for any task that changes files. Don't work in the main checkout, and don't reuse a worktree from an earlier task.
- **Rebase the worktree's branch on `main` whenever required:** when `main` has moved since the branch was created, before handing the work over, and before anything is merged. Rebase, don't merge `main` into the branch.
- **Committing in that worktree never needs consent.** Commit as the work progresses. Anywhere else (the main checkout, a worktree you didn't create for the task), ask first.
- **Never push to `main` without explicit consent.** Pushing to `main` is the deploy: Flux and doco-cd act on it. That covers every way of getting commits onto the remote `main`, merging a PR included. Never run `git push` autonomously: stop after committing and let the user push themselves, or explicitly ask and wait for a yes.
- **Exception: `/pr-steward`.** Once the user invokes it on a pull request, that run may push fixes to the PR's own head branch, and `--force-with-lease` it after rebasing on `main`, without asking each time. It covers only that branch, for that run: never `main`, never a merge, and never another branch or PR (the skill lists its limits).
