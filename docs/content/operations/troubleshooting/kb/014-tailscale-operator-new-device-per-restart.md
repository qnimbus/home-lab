---
description: Every Tailscale operator restart adds a new tailscale-operator-N device to the tailnet
---

# KB-014 :: Tailscale operator joins as a new device after every restart

## Symptom

The tailnet's Machines page fills up with `tailscale-operator-1`,
`tailscale-operator-2` and so on, one more after each operator restart. Only
the newest is connected. The operator logs, on every start:

```text
LocalBackend state is NeedsLogin; running StartLoginInteractive...
To start this tsnet server, restart with TS_AUTHKEY set, or go to: https://login.tailscale.com/a/...
```

The operator then signs in again with its OAuth client and works normally, so
nothing else looks wrong.

## Cause

The operator keeps its own tailnet identity (machine key, node key, profile)
in a Secret named after the release, `tailscale-operator` (the `OPERATOR_SECRET`
env var). The ExternalSecret holding the OAuth client wrote to a Secret of the
same name. External Secrets owns its target Secret and replaces its whole
contents on every sync, so each refresh erased the operator's keys and left
only `client_id` and `client_secret`.

On the next restart the operator found no identity, signed in as a new device,
and the tailnet added a suffix because `tailscale-operator` was still taken.

Check which keys the Secret holds:

```sh
kubectl -n network get secret tailscale-operator -o json | jq '.data | keys'
```

A healthy Secret has `_machinekey`, `_profiles`, `_current-profile` and a
`profile-<id>`. `client_id` and `client_secret` there mean the two Secrets
have merged again.

## Fix

Give the OAuth client a Secret of its own. The ExternalSecret writes
`tailscale-operator-oauth`, which is the chart's default with
`fullnameOverride: tailscale-operator`, so the HelmRelease needs no
`oauthSecretVolume`. See the
[network README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/network/README.md).

When Flux prunes the old ExternalSecret, the old Secret goes with it, so the
operator signs in once more. After that:

1. Remove every stale `tailscale-operator*` device in the Tailscale admin
   console, keeping the connected one, and rename it `tailscale-operator`.
2. Restart the operator: `kubectl -n network rollout restart deploy/tailscale-operator`.
   The same device should reconnect, with no `NeedsLogin` in the log.

## Prevention

An ExternalSecret's target must never be a Secret that the app or operator
also writes to itself: External Secrets replaces its contents on every sync.
Before naming a target, check that the chart doesn't use that Secret name for
state.

## Seen

2026-12-10: the OAuth ExternalSecret's target was `tailscale-operator`, and
eleven stale operator devices had built up since the ExternalSecret was added
in September.
