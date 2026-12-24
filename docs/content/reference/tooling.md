---
description: The workstation tools mise pins, the pre-commit hooks, validating by hand, and what each GitHub workflow does
---

# Tooling & Validation

The repository is infrastructure, not an application: "correct" means the manifests render and lint cleanly. That is checked in three places: the pre-commit hooks on your machine, the `validate` workflow on every pull request, and [konflate](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/flux-system/konflate) in the cluster, which renders each pull request with flate and posts the diff.

## mise

[mise](https://mise.jdx.dev) pins every tool in [`.mise/config.toml`](https://github.com/qnimbus/home-lab/blob/main/.mise/config.toml), with a lockfile next to it, and sets the environment the tools expect:

| Variable                | Points at                                         |
| ----------------------- | ------------------------------------------------- |
| `KUBECONFIG`            | `kubeconfig` at the repository root               |
| `TALOSCONFIG`           | `talosconfig` at the repository root              |
| `FLATE_PATH`            | `kubernetes/clusters/main`, for `flate`           |
| `MINIJINJA_CONFIG_FILE` | `.minijinja.toml`, for the Talos templates        |
| `JUST_UNSTABLE`         | `1`, for the `just` features the recipes use      |

`mise install` installs the tools and then runs the `postinstall` hook: `lefthook install`, which sets up the pre-commit hooks, and `ansible-galaxy install` for the collections in `ansible/requirements.yaml`.

!!! warning "In a worktree, run cluster tools through mise"

    The paths above are resolved when an interactive shell enters the directory. A command started from a process that inherited the main checkout's environment, such as an agent session in a `.claude/worktrees/` worktree, still has the main checkout's paths. `flate` and `just k8s apply-ks`/`delete-ks` then render `main`'s manifests, not the worktree's, without any warning. Run them as `mise exec -- <command>`, or set `FLATE_PATH="$PWD/kubernetes/clusters/main"`.

Every tool is on a backend mise ships (a registry name, `aqua:`, `github:`, `pypi:` or `npm:`), never a plugin: Renovate regenerates the lockfile in safe mode, which refuses plugins. [mise conventions](conventions/mise.md) has the rules for changing a tool and how to test a lockfile change the way Renovate runs it.

## Pre-commit hooks

[lefthook](https://lefthook.dev) runs these on `git commit`, on the staged files that match, in parallel ([`.lefthook.yaml`](https://github.com/qnimbus/home-lab/blob/main/.lefthook.yaml)). Hooks marked *fixes* rewrite the files and stage the result. `LEFTHOOK=0 git commit` skips them all.

| Hook                | Runs on                                          | Does                                                                                                   |
| ------------------- | ------------------------------------------------ | ------------------------------------------------------------------------------------------------------ |
| `format-mise`       | `.mise/config.toml`                              | `mise fmt`, then `mise lock` for linux-x64, linux-arm64 and macos-arm64. *Fixes*                       |
| `format-yaml`       | YAML                                             | `oxfmt`, then `yamllint` on the result (its `braces` and `quoted-strings` rules agree with oxfmt). *Fixes* |
| `format-json`       | JSON, JSONC, JSON5                               | `oxfmt`. *Fixes*                                                                                       |
| `format-markdown`   | Markdown, not `docs/content/`                    | `oxfmt`. *Fixes*. The docs site needs 4-space indents that oxfmt would rewrite, and its generated tables would no longer match |
| `format-shellcheck` | `*.sh`                                           | `shellcheck`                                                                                           |
| `arbitre`           | workflows                                        | `arbitre`                                                                                              |
| `zizmor`            | workflows and composite actions                  | `zizmor --offline`: workflow security checks                                                           |
| `validate-renovate` | `.renovaterc.json5`                              | Renovate's own config validator, at the Renovate version pinned in the hook                            |
| `docs-apps`         | `kubernetes/apps`, the Applications page         | Fails while the [app tables](../platforms/kubernetes/applications.md) are out of date or an app has no purpose: run `just docs apps` |
| `docs-recipes`      | the justfiles, the Just recipes page             | Fails while the [recipe page](just-recipes.md) is out of date or a recipe has no `[doc]`: run `just docs recipes` |
| `docs-glossary`     | the Glossary page, `docs/includes/`              | Fails while the [glossary](glossary.md) tooltips are out of date or an entry's anchor isn't its slug: run `just docs glossary` |

The hooks don't run during a merge or a rebase.

## Validating by hand

```bash
kustomize build kubernetes/apps/<namespace>/<app>/app     # must render; ${APP}-style variables stay literal
yamllint --config-file .yamllint.yaml kubernetes/apps/<namespace>/<app>
docker compose -f docker/nas/NN-<app>/docker-compose.yaml config --quiet   # warnings about unset ${VAR}s are expected
mise exec -- just k8s apply-ks <namespace> <app>          # render with flate and apply, before merging
just docs build                                           # the docs site, strictly, as CI builds it
```

`lefthook run pre-commit --all-files` runs every hook on the whole repository.

## GitHub Actions

| Workflow                                                                                                   | Runs                                                      | Does |
| ---------------------------------------------------------------------------------------------------------- | --------------------------------------------------------- | ---- |
| [Validate Manifests](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/validate.yaml)        | every pull request, and on `main`                         | Installs the tools from the mise lockfile (a broken lockfile fails the run only when the change touches `.mise/`), builds every kustomize overlay under `kubernetes/` and validates it with `flux-schema`, then runs the `validate-renovate`, `docs-apps`, `docs-recipes` and `docs-glossary` hooks and builds the docs site strictly. The other hooks run only on your machine |
| [Claude Review](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/claude-review.yaml)        | a same-repo, non-draft pull request when opened, marked ready or reopened, and on each Renovate push | Claude reviews the change and posts one verdict comment with inline findings. The owner commenting `/bot-review` asks for a fresh review. `just github merge` shows the verdict before each merge. Its OAuth token is `op://GitHub/claude-review/CLAUDE_CODE_OAUTH_TOKEN` |
| [Image Pull](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/image-pull.yaml)              | a pull request that touches `kubernetes/`, on the cluster's runner | Pulls the images the change adds onto one node with talosctl. After the merge, Spegel serves them to the other nodes |
| [Docs](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/docs.yaml)                          | a push to `main` that touches `docs/` or the zensical pin | Publishes the site to GitHub Pages at `docs.clustrs.dev` |
| [Renovate](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/renovate.yaml)                  | hourly at :50, started by the cluster's `workflow-dispatch` CronJob because GitHub skips most scheduled runs (the workflow's own schedule is the fallback); on a change to its config; or by hand (with a dry-run option) | Opens the dependency update pull requests, as the bot App. Always GitHub-hosted, so it keeps running while the cluster is down |
| [Yanked Images](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/yanked-images.yaml)        | every 2 hours at :17, or by hand                          | Asks each registry for every image and OCI chart the repo pins (flate's rendered images, chart defaults included, the `docker/nas` Compose images and every `ocirepository.yaml`), by tag and by digest, with [`yanked-images.sh`](https://github.com/qnimbus/home-lab/blob/main/.github/scripts/yanked-images.sh). One the registry answers not-found for opens a `type/security` issue naming the files that pin it: a deleted release has often been withdrawn as compromised. Other registry errors only warn. GitHub-hosted. [`just github yanked-images`](just-recipes.md#just-github) runs the same check locally, without opening issues |
| [Labeler](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/labeler.yaml)                    | every same-repo pull request                              | Labels it by the paths it touches |
| [Label Sync](https://github.com/qnimbus/home-lab/blob/main/.github/workflows/label-sync.yaml)              | daily at 00:10 UTC, and on a change to `.github/labels.yaml` | Makes the repository's labels match `.github/labels.yaml` |

Labeler and Label Sync run on the runner the `RUNNER` repository variable names: unset is the in-cluster runner, and `ubuntu-26.04` is GitHub-hosted, for while the cluster is down. [`just github runner*`](just-recipes.md#just-github) switches it.
