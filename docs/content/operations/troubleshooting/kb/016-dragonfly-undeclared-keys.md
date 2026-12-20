---
description: 'An app on Dragonfly logs script tried accessing undeclared key'
---

# KB-016 :: Dragonfly refuses a script with `undeclared key`

## Symptom

An app that uses Dragonfly logs this, for paperless about once a second:

```text
redis.exceptions.ResponseError: Error running script (call to 9a2b966a0a2d2d0e36ec32bc30fc89342b94a4bf): @user_script:7: -ERR script tried accessing undeclared key, key: _kombu.binding_permanent.reply.celery.pidbox
```

Its Dragonfly logs the same error. The rest of the app may keep working:
paperless still ran its tasks.

## Cause

A Lua script touches a key that the client didn't pass in `KEYS`, usually
because the script builds the key's name itself. Redis allows that. Dragonfly
refuses it by default, because it locks only the declared keys while a script
runs.

In paperless the script comes from kombu, Celery's messaging library, which
since 5.7 uses it to delete stale queue bindings. A failed cleanup is tried
again right away instead of a minute later, hence the stream of errors.

## Fix

Start that app's Dragonfly with
`--default_lua_flags=allow-undeclared-keys`, with a patch in the app's
`app/kustomization.yaml`:

```yaml
patches:
  - patch: |-
      - op: add
        path: /spec/args/-
        value: --default_lua_flags=allow-undeclared-keys
    target:
      group: dragonflydb.io
      kind: Dragonfly
```

Not in `spec.patches` of its `ks.yaml`, which
[`cluster-apps` replaces](../../../infrastructure/architecture/gitops.md#cluster-wide-defaults).
Deploying it restarts that Dragonfly, which may lose queued tasks.

## Prevention

Don't set the flag in the shared `dragonfly` component: with it, every Lua
script stops all other commands on the instance while it runs. That doesn't
matter for a small queue, but can for a busy cache.

## Seen

2026-12-20: paperless, with kombu 5.7.0 on Dragonfly v2.2.1. See the
[`default` notes](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/default/README.md#gotchas).
kombu has no fix yet; its
[pull request #2924](https://github.com/celery/kombu/pull/2924) documents the
same flag.
