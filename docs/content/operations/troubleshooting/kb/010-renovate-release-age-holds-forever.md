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

Docker Hub limits anonymous requests to a repository's newest 1,000 tags and
answers `403 pagination offset too large` after that. Before Renovate 45.29.0
that 403 threw away every timestamp, which is why bykaj signs Renovate in to
Docker Hub. Since then Renovate keeps the timestamps of the pages it fetched,
newest first, so only tags older than the newest 1,000 lose theirs
([renovatebot/renovate#47458](https://github.com/renovatebot/renovate/pull/47458)).
Renovate here doesn't sign in, and needs to only if Docker Hub starts refusing
its anonymous requests altogether: a 403 from `hub.docker.com` on the first
page, just before the line under Fix.

## Fix

In Renovate's debug log, look for
`Marking N release(s) as pending, as they do not have a releaseTimestamp`.
Then either take the image from Docker Hub, if upstream publishes it there
(compare digests first), or set `minimumReleaseAgeBehaviour:
"timestamp-optional"` on the rule, and updates go through without the age
check.

## Prevention

The [Renovate conventions](../../../reference/conventions/renovate.md#a-three-day-hold-where-a-bad-release-costs-most)
say a release-age rule needs an image from a registry that gives timestamps.
