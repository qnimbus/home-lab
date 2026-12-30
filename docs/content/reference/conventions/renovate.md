---
paths:
  - ".renovaterc.json5"
  - ".github/workflows/renovate.yaml"
  - "kubernetes/talos/version.yaml"
  - "**/ocirepository.yaml"
  - "**/helmrelease.yaml"
  - "docker/nas/*/docker-compose.yaml"
  - "kubernetes/apps/system-upgrade/**"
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

A file downloaded from a GitHub release, pinned by version and checksum
(Navidrome's OIDC plugin), has its own marker,
`# renovate-attachment: <owner>/<repo>`, above a `<version>@sha256:<sum>`
value. A manager in `.renovaterc.json5` updates both and matches only the
files it lists.

## Betas that look like releases

Some projects push pre-releases to the registry under ordinary version tags,
and mark them only on GitHub (n8n's betas, Sonarr's 5.x). Renovate can't
tell them apart. Hold such an image back with a rule in `.renovaterc.json5`,
with a comment saying why:

- `allowedVersions` when a whole major is pre-release (Sonarr `<5`). Raise
  it by hand once the major is stable.
- A cap that Renovate raises itself when each new minor starts as betas
  (n8n). A custom manager reads the newest GitHub release that isn't a
  pre-release into the rule's `allowedVersions`, and automerges it after
  `7 days`. The images get no `minimumReleaseAge`: while the cap's version
  is too young, Renovate would take an older beta below it.

A release age alone doesn't keep betas out. It only delays them, and n8n's
betas turn old enough before the patch that gets promoted does.

## A three-day hold where a bad release costs most

LiteLLM and Hermes wait three days before Renovate proposes a release
(`minimumReleaseAge: "3 days"`). LiteLLM has shipped a malicious release
that upstream deleted within hours (BerriAI/litellm#47826); Hermes is an
agent with a shell and keys to the house and the cluster. A compromised
tag is usually found and pulled within that window.

- **The same rule fits an image whose compromise would reach credentials
  or act on its own**, as the egress-policy classes on the network
  policies page describe. Only the user decides on a new one.
- **Take the image from Docker Hub.** Other registries give no release
  timestamps, and the rule then holds every update for good. On Docker
  Hub the clock is the tag's last push, so a re-pushed tag waits again.
  Renovate needs no Docker Hub login for it: anonymous requests see only
  a repository's newest 1,000 tags, and Renovate keeps their timestamps.
  An update that never comes:
  [KB-010](../../operations/troubleshooting/kb/010-renovate-release-age-holds-forever.md).
- **No automerge rule for it, and don't merge its PR while
  `renovate/stability-days` is pending.** The hold only works if the PR
  waits too.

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
