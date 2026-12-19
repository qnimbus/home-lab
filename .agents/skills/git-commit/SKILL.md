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

Optionally run `git commit -m "message"` if user confirms
