---
description: 'An image with a minimumReleaseAge rule never gets an update PR'
---

# KB-010 :: Renovate never updates an image with a release-age rule

From [bykaj's KB-015](https://docs.bykaj.com/operations/troubleshooting/kb/015-renovate-release-age-holds-forever/), adapted to this repository. Not seen in this cluster yet.

## Symptom

An image covered by a `minimumReleaseAge` rule in `.renovaterc.json5` never
gets an update PR, and the PR list doesn't say why. The Dependency Dashboard
lists it under "Pending Status Checks".

## Cause

The age check needs release timestamps, and Renovate's Docker datasource only
gets them from Docker Hub; GHCR, quay.io and the others give none. Since
Renovate 42, `minimumReleaseAgeBehaviour` defaults to `timestamp-required`,
so an update without a timestamp is held forever.

Docker Hub can lose them too: for anonymous requests it pages through only a
repository's first 1,000 tags and answers `403 pagination offset too large`
after that. Renovate then falls back to the registry's tag list, which has no
timestamps. Renovate here doesn't sign in to Docker Hub, and n8n (over 8,000
tags) still gets its PRs, so this hasn't hit us.

## Fix

In Renovate's debug log, look for
`Marking N release(s) as pending, as they do not have a releaseTimestamp`.
Then either take the image from Docker Hub, if upstream publishes it there
(compare digests first), or set `minimumReleaseAgeBehaviour:
"timestamp-optional"` on the rule, and updates go through without the age
check.

## Prevention

The [Renovate conventions](../../../reference/conventions/renovate.md#betas-that-look-like-releases)
say a release-age rule needs an image from a registry that gives timestamps.
