---
name: git-commit
description: Generate well-formatted git commit messages following conventional commit standards
---

# Git commit messages

Conventional Commits, `<type>(<scope>): <subject>`. The scope is the app, namespace or area the change
touches: `fix(pgadmin)`, `docs(app-notes)`.

- **Subject**: imperative, lower case, no full stop, and specific enough to read on its own in `git log`.
- **Body**, when the subject doesn't say why: what changed and why, not how, wrapped at 72 characters.
- **Footers**: `Fixes #123` and `BREAKING CHANGE: <description>`.

Per `AGENTS.md`: in the worktree created for the task, commit without asking; anywhere else, ask first. Never push unasked.
