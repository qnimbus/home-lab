# security

Identity for the cluster's apps: [Pocket ID](https://pocket-id.org), an OIDC provider whose users sign in with passkeys only. It is public, on `envoy-external` at the apex of `${DOMAIN_ID}`, because every device that logs in to an OIDC app has to reach it.

## Apps

| App       | What it does                         | Notes                                                                                                         |
| --------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------- |
| pocket-id | OIDC provider, passkey-only sign-ins | `${DOMAIN_ID}`; SQLite on a kopiur-backed PVC ([`components/kopiur`](../../components/kopiur/README.md)), 1Gi |

## How it fits together

**Everything Pocket ID knows lives in its SQLite database** (`/app/data/pocket-id.db`) on the `pocket-id` PVC, next to uploaded logos: users, passkeys, groups, OIDC clients and their secrets, and the settings made in its admin UI (SMTP included). None of it is in Git, so the kopiur backup is the only copy.

**Secrets** come from the 1Password item `pocket-id`: `ENCRYPTION_KEY`, which encrypts the signing keys and other secrets in the database, and `MAXMIND_LICENSE_KEY`, with which Pocket ID downloads MaxMind's GeoLite2 City database to show where a sign-in came from.

**Mail** (sign-in notifications, one-time login codes) goes through [`mail/smtp-relay`](../mail/smtp-relay/), configured in the admin UI under Application Configuration → Email: host `smtp-relay.mail.svc.cluster.local`, port `25`, no TLS, no credentials, and a sender under `notifications.vanwetten.id` (see `MAIL_FROM_ADDRESS` in [`cluster-settings`](../../components/cluster-settings/README.md)).

## Operating

```bash
just k8s browse-pvc security pocket-id
```

On a fresh install, create the first admin at `https://${DOMAIN_ID}/setup` straight away: until then, anyone who reaches that page can.

## Gotchas

- **`ENCRYPTION_KEY` is effectively irreversible.** It encrypts the token signing key stored in the database, so a restored database is useless without the key it was written with. It was generated once (`openssl rand -base64 32`); don't rotate it.
- **The image runs as UID 1000 without a `PUID`/`PGID` dance.** Its entrypoint only `chown`s `/app/data` and drops privileges when started as root; as any other user it runs the binary directly, and `fsGroup` makes the volume writable.
- **`ICON_LIBRARY_URL` points at the selfh.st icons on GitHub.** The default, a jsDelivr mirror of the same repository, only serves icons it already has cached: the repository is over jsDelivr's 50 MB GitHub limit, so every other icon fails with a 403 or 429.
- **`TRUST_PROXY: "true"`**: without it Pocket ID logs and geolocates every sign-in as coming from the Envoy pod.
- **The `groups` claim is only sent when a client asks for the `groups` scope.** A client that restricts access by group must request it, or every user looks group-less.
- **`TZ` is `${CLUSTER_TIMEZONE}`** because Pocket ID formats the time in its "sign-in from a new device" email on the server, in the process's timezone. Without it the mail shows UTC. The admin UI renders times in the browser and isn't affected.
