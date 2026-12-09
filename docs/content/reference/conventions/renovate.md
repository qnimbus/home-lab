---
description: When a version needs a renovate comment, and when a built-in manager covers it
---

# Renovate conventions

Prefer Renovate's built-in managers over manual `# renovate:` comments.
The `home-operations/renovate-presets` default preset enables `flux`,
`helm-values`, `kubernetes` and `kustomize`, next to Renovate's defaults
such as `github-actions` and `docker-compose`. These read versions from the
manifest structure, so no comment is needed.

The preset decides which files each manager scans: `flux` and `kubernetes`
read every YAML file in the repo, `helm-values` only `values.yaml` and
HelmRelease files. Don't set `managerFilePatterns` in `.renovaterc.json5`
to narrow that: Renovate adds those patterns to the preset's, it never
replaces them. Exclude paths with `ignorePaths` instead, which does replace
the inherited list, so keep `config:recommended`'s entries in it.

## No `# renovate:` comment on a field a native manager covers

An `OCIRepository`/`HelmRelease`/`GitRepository` version field (e.g.
`spec.ref.tag`) is read by the `flux` manager from `spec.url` plus that
field; an `image:` by `kubernetes` or `helm-values`. A comment on top makes
the custom regex manager detect the same dependency a second time.

## Where the comment does belong

On a version no native manager parses: `kubernetes/talos/version.yaml`,
a version field of a custom resource (tuppr's `TalosUpgrade`), a
non-image version inside a Helm values file (`distribution.version` of
`flux-instance`), a shell script.

Use the existing format, on the line above the value:

```yaml
# renovate: datasource=<datasource> depName=<name>
```

The regex manager that matches it is not defined in this repo. It comes from
the `home-operations/renovate-presets` that `.renovaterc.json5` extends.

One exception carries a third field, `versioning=<regex>`: the LiteLLM model
aliases in `kubernetes/apps/ai/litellm/app/litellmproxy.yaml`, where a model
ID is the version and each family needs its own regex. A manager in
`.renovaterc.json5` matches only that file. Don't drop the field to fit the
format above.

If unsure whether a manager covers a field, check
`docs.renovatebot.com/modules/manager/<name>/` before adding a comment.

## Betas that look like releases

Some projects push pre-releases to the registry under ordinary version tags,
and mark them only on GitHub (n8n's betas, Sonarr's 5.x). Renovate can't
tell them apart. Hold such an image back with a rule in `.renovaterc.json5`,
with a comment saying why:

- `allowedVersions` when a whole major is pre-release (Sonarr `<5`). Raise
  it by hand once the major is stable.
- `minimumReleaseAge` when each new minor starts as a beta and is promoted
  on a schedule (n8n, `7 days`). It needs release timestamps, so the image
  comes from a registry that gives them: Docker Hub does, GHCR doesn't.

## A source that stops publishing is silent

When a registry stops publishing a dependency, Renovate finds nothing newer
and opens no PR. Nothing in the Dependency Dashboard says so. bykaj's Cilium
stayed on 1.18.6 this way when `charts-mirror` stopped carrying it.
`abandonmentThreshold` doesn't catch it: it needs release timestamps, and
GHCR, where the mirror lives, gives none.

- **A chart on `ghcr.io/home-operations/charts-mirror` is the likely case.**
  When upstream starts publishing an OCI chart itself, move to it (see
  [Helm chart sources](helm-sources.md)).
- **When a core component (Cilium, Flux, Rook, cert-manager, a CSI driver)
  hasn't had a PR in a few months**, compare its pinned version with
  upstream's latest release before assuming none came out.
