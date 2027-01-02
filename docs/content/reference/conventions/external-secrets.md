---
paths:
  - "**/externalsecret*.yaml"
  - "**/pushsecret*.yaml"
  - "docker/nas/.doco-cd.yaml"
description: How to write an ExternalSecret against the onepassword store, how to name the 1Password items it reads, and how to tag the ones a PushSecret writes
---

# ExternalSecret conventions

How an `ExternalSecret` reads 1Password through the `onepassword` `ClusterSecretStore`. [Secrets](../../infrastructure/architecture/secrets.md) has how the pieces fit together; this page has the rules. Agents read it whenever they touch an `ExternalSecret` or a `PushSecret`: keep it short.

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

## Exception: only some of an item's fields

`dataFrom.extract` copies **every** field of an item into the Secret. When the Secret must hold only some of them, list those fields as `data` entries instead:

- **`system/kopiur`:** kopiur copies `kopiur-repository-secret` into every namespace that backs up. The `kopiur` item also holds the kopia UI's login, which must not travel along, so the Secret reads only `KOPIA_PASSWORD`.
- **`flux-system/flux-instance`:** Flux needs three fields of the `GitHub App` item. Its other fields (`CLIENT_ID`, notes) stay out of `flux-github-app`.
- **`ai/homepage-mcp`:** LiteLLM needs only `MCP_TOKEN` of the `homepage` item, which also holds the dashboard's API keys.

Each entry keeps the field's own name (`secretKey` is the `property`), with no prefix and no template. The manifest then shows exactly which fields leave 1Password, under which names. If the reader needs a different key, rename the 1Password field, not the key:

```yaml
spec:
  data:
    - secretKey: githubAppID
      remoteRef:
        key: GitHub App
        property: githubAppID
```

## Exception: a component's item

[`components/gateway-oidc`](../../platforms/kubernetes/components.md#gateway-oidc) reads the item `${APP}` without a rewrite: its fields (`OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`) are the same in every app's item, and its template names every key of the Secret.

## Tag every item a `PushSecret` writes

Every `spec.data[]` entry of a `PushSecret` sets the 1Password tag `pushsecret`. The tag separates the items the cluster writes from the ones kept by hand, which never get it:

```yaml
spec:
  data:
    - match:
        secretKey: api-key
        remoteRef:
          property: api-key
          remoteKey: <1password-item-name>
      metadata:
        apiVersion: kubernetes.external-secrets.io/v1alpha1
        kind: PushSecretMetadata
        spec:
          tags:
            - pushsecret
```

- **Repeat it on every entry.** The `ClusterSecretStore` has no default for tags, and each entry is pushed on its own.
- **The list replaces all of the item's tags**, on existing items too. A tag added by hand in 1Password is gone after the next sync, so add any other tag here.
- **Removing the block leaves the tag** on the item.

List the tagged items with `op item list --vault homelab --tags pushsecret`.

## 1Password item titles must differ in more than case

This one is a trap, not an exception. Everything that reads 1Password finds an item by its title and ignores case: an ExternalSecret's `key`, `op`, and doco-cd's `op://` references. To them, `unifi` and `Unifi` are the same item.

When two such items exist, every lookup of either one fails (`expected one 1Password Item matching: 'unifi', got 2`), in every app that reads them, until one is renamed or archived. Nothing breaks at once, because the Secrets keep their last values. It shows up later: ExternalSecrets stop syncing, a rotated credential never arrives, and a new app's Secret is never created.

Before creating an item, search the vault for its title in any case: `op item list --vault homelab --format json | jq -r '.[].title' | grep -ix '<title>'`. A credential for an app that already has an item goes into that item as more fields, not into a new item.
