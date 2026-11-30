---
description: Per-app settings, operating notes and gotchas the manifests don't show
---

# App Notes

Notes on apps where the manifests don't tell the whole story: settings kept
in the app's own UI or database, commands for operating it, and the reasons
behind values that look arbitrary. Grouped by namespace, in the order of
[Applications](applications.md). An app without a note here has nothing worth
saying beyond its manifests and its namespace's page or README.

## security

### Pocket ID

[Pocket ID](https://pocket-id.org) is the cluster's OIDC provider: users sign
in with passkeys only. It is public, on `envoy-external` at the apex of
`${DOMAIN_ID}` (`vanwetten.id`), because every device that logs in to an OIDC
app has to reach it. Manifests:
[`kubernetes/apps/security/pocket-id`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/security/pocket-id).

- **Everything it knows is in its SQLite database**
  (`/app/data/pocket-id.db`) on the `pocket-id` PVC, next to uploaded logos:
  users, passkeys, groups, OIDC clients and their secrets, and every setting
  made in its admin UI, SMTP included. None of it is in Git, so the
  [kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/components/kopiur/README.md)
  backup is the only copy.
- **Secrets** come from the 1Password item `pocket-id`: `ENCRYPTION_KEY`,
  which encrypts the signing keys and other secrets in the database, and
  `MAXMIND_LICENSE_KEY`, with which it downloads MaxMind's GeoLite2 City
  database to show where a sign-in came from. Only the license key is
  needed, no account ID.
- **A database is only usable with the `ENCRYPTION_KEY` it was written
  with.** A kopiur restore needs the key as it was at backup time, so rotate
  it only with `encryption-key-rotate` (below), never by changing the
  1Password item alone.
- **First admin:** on a fresh install, create it at `https://${DOMAIN_ID}/setup`
  straight away: until then, anyone who reaches that page can. The sign-in
  page only works for an account that already has a passkey.
- **`ICON_LIBRARY_URL`** points at the selfh.st icons on GitHub. The default,
  a jsDelivr mirror of the same repository, only serves icons it already has
  cached: the repository is over jsDelivr's 50 MB limit, so every other icon
  fails with a 403 or 429.
- **`TRUST_PROXY: "true"`**: without it Pocket ID logs and geolocates every
  sign-in as coming from the Envoy pod.
- **`TZ` is `${CLUSTER_TIMEZONE}`** because the "sign-in from a new device"
  email formats its time on the server. The admin UI renders times in the
  browser and isn't affected.
- **The `groups` claim is only sent when a client asks for the `groups`
  scope.** A client that restricts access by group must request it, or every
  user looks group-less.
- **It runs as UID 1000 without `PUID`/`PGID`.** The image's entrypoint only
  `chown`s `/app/data` and drops privileges when started as root; as any
  other user it runs the binary directly, and `fsGroup` makes the volume
  writable.

#### Mail

Sign-in notifications and one-time login codes go through
[`mail/smtp-relay`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/mail/smtp-relay)
on its ClusterIP. Set it in the admin UI under Application Configuration →
Email:

| Field | Value |
| --- | --- |
| SMTP Host | `smtp-relay.mail.svc.cluster.local` |
| SMTP Port | `25` |
| SMTP User, SMTP Password | empty |
| SMTP From | `noreply@notifications.vanwetten.id` |
| SMTP TLS Option | None |
| Skip Certificate Verification | off |

The relay takes in-cluster mail without credentials or TLS and forwards it to
Resend over STARTTLS. It rejects any envelope sender outside
`notifications.vanwetten.id`, so the From address must stay in that domain.

#### Operating

```bash
just k8s browse-pvc security pocket-id
kubectl exec -n security deploy/pocket-id -- /app/pocket-id one-time-access-token <username or email>
kubectl exec -n security deploy/pocket-id -- /app/pocket-id encryption-key-rotate --new-key <new key> --yes
```

- **`one-time-access-token`** prints a single-use sign-in link, for a lost
  passkey or a new device that has none yet. Add a passkey in the account's
  settings after signing in with it.
- **Rotating `ENCRYPTION_KEY`:** run `encryption-key-rotate` in the pod, then
  put the new key in the `pocket-id` 1Password item straight away and run
  `just k8s sync-es security pocket-id`. Reloader restarts the pod once the
  Secret changes.
