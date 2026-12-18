---
description: How to write an ExternalSecret against the onepassword store, and how to name the 1Password items it reads
---

# ExternalSecret conventions

How an `ExternalSecret` reads 1Password through the `onepassword` `ClusterSecretStore`. [Secrets](../../infrastructure/architecture/secrets.md) has how the pieces fit together; this page has the rules. `AGENTS.md` imports it, so agents get it in every session: keep it short.

## `dataFrom.extract` with a prefix

Default to `dataFrom.extract` + `rewrite.regexp` rather than listing individual `data` entries:

```yaml
spec:
  dataFrom:
    - extract:
        key: <1password-item-name>
      rewrite:
        - regexp:
            source: (.*)
            target: <APP>_$1 # the app's name in capitals: PLEX_$1
```

A 1Password field named `API_KEY` becomes `PLEX_API_KEY` in the Kubernetes Secret. Name 1Password fields **without** the application prefix: the rewrite adds it.

## Exception: an item several apps read

A 1Password item shared by several apps keeps one prefix in all of them, named after the item rather than the app: every ExternalSecret reading `cloudflare` rewrites to `CF_$1`. The same field then has the same name wherever it is used. Find an item's prefix before adding a consumer: `grep -rn -A5 "key: <1password-item-name>" kubernetes`.

An app that reads several items of its own also prefixes each after its item, so their fields can't collide: `smtp-relay` reads `resend-notifications` and `resend-scan` as `RESEND_NOTIFICATIONS_$1` and `RESEND_SCAN_$1`.

## Remapping with `template`

When the app expects env var names that differ from the rewritten keys, add a `template` to remap them:

```yaml
spec:
  target:
    template:
      data:
        EXPECTED_KEY_NAME: "{{ .PREFIXED_KEY }}"
```

The template runs **after** the rewrite, so reference keys by their post-rewrite names. A wrong key renders an empty value with no error.

## Exception: discrete `data` + `remoteRef.property`

Only when both hold: the Secret needs specific fields of an item rather than all of them, and each key must be the bare field name, with no prefix (as in `flux-system/flux-instance`). `system/kopiur` is the other case: the repository Secret is copied into every namespace that backs up, so it reads only `KOPIA_PASSWORD` from its item. When a key would need another name, rename the 1Password field rather than the key.

```yaml
spec:
  data:
    - secretKey: githubAppID
      remoteRef:
        key: <1password-item-name>
        property: githubAppID
```

## Exception: a component's item

[`components/gateway-oidc`](../../platforms/kubernetes/components.md#gateway-oidc) reads the item `${APP}` without a rewrite: its fields (`OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`) are the same in every app's item, and its template names every key of the Secret.

## Item titles differ in more than case

`key` is an item's title, and External Secrets and `op` match titles without regard to case; doco-cd's `op://` references go by title too. Two items whose titles differ only in case (`unifi` and `Unifi`) make every lookup of either fail with `expected one 1Password Item matching: 'unifi', got 2`, in every app that reads them, until one is renamed or archived. The Secrets keep their last values meanwhile, so nothing breaks at once.

Before creating an item, search the vault for its title in any case: `op item list --vault homelab --format json | jq -r '.[].title' | grep -ix '<title>'`. A credential for an app that already has an item goes into that item as more fields, not into a new item.
