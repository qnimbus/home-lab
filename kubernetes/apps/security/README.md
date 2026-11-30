# security

Identity for the cluster's apps: [Pocket ID](https://pocket-id.org), an OIDC provider whose users sign in with passkeys only. It is public, on `envoy-external` at the apex of `${DOMAIN_ID}`, because every device that logs in to an OIDC app has to reach it.

## Apps

| App       | What it does                         | Notes                                                                                                         |
| --------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------- |
| pocket-id | OIDC provider, passkey-only sign-ins | `${DOMAIN_ID}`; SQLite on a kopiur-backed PVC ([`components/kopiur`](../../components/kopiur/README.md)), 1Gi |

## How it fits together

**Everything Pocket ID knows lives in its SQLite database** (`/app/data/pocket-id.db`) on the `pocket-id` PVC, next to uploaded logos: users, passkeys, groups, OIDC clients and their secrets, and the settings made in its admin UI (SMTP included). None of it is in Git, so the kopiur backup is the only copy.

**Secrets** come from the 1Password item `pocket-id`: `ENCRYPTION_KEY`, which encrypts the signing keys and other secrets in the database, and `MAXMIND_LICENSE_KEY`, with which Pocket ID downloads MaxMind's GeoLite2 City database to show where a sign-in came from.

**Mail** (sign-in notifications, one-time login codes) goes through [`mail/smtp-relay`](../mail/smtp-relay/) on its ClusterIP. It is set in the admin UI under Application Configuration → Email, not in Git:

| Field                         | Value                                |
| ----------------------------- | ------------------------------------ |
| SMTP Host                     | `smtp-relay.mail.svc.cluster.local`  |
| SMTP Port                     | `25`                                 |
| SMTP User, SMTP Password      | empty                                |
| SMTP From                     | `noreply@notifications.vanwetten.id` |
| SMTP TLS Option               | None                                 |
| Skip Certificate Verification | off                                  |

The relay takes in-cluster mail without credentials and without TLS, and forwards it to Resend over STARTTLS. It rejects any envelope sender outside `notifications.vanwetten.id` (`MAIL_FROM_ADDRESS` in [`cluster-settings`](../../components/cluster-settings/README.md) is the same address), so the From address must stay in that domain.

## Operating

```bash
just k8s browse-pvc security pocket-id
kubectl exec -n security deploy/pocket-id -- /app/pocket-id one-time-access-token <username or email>
```

On a fresh install, create the first admin at `https://${DOMAIN_ID}/setup` straight away: until then, anyone who reaches that page can. The sign-in page only works for an account that already has a passkey.

`one-time-access-token` prints a single-use sign-in link for a user, for when a passkey is lost or a new device has none yet. Add a passkey under the account's settings after signing in with it.

**Rotating `ENCRYPTION_KEY`**: re-encrypt the database in the running pod with `kubectl exec -n security deploy/pocket-id -- /app/pocket-id encryption-key-rotate --new-key <new key> --yes`, then put the new key in the `pocket-id` 1Password item straight away and run `just k8s sync-es security pocket-id`. Reloader restarts the pod once the Secret changes.

## Gotchas

- **A database is only usable with the `ENCRYPTION_KEY` it was written with.** The key encrypts the token signing key and the other secrets stored in it. A kopiur restore needs the key from 1Password as it was at backup time, so rotate it only with `encryption-key-rotate` (above), never by changing the 1Password item alone.
- **The image runs as UID 1000 without a `PUID`/`PGID` dance.** Its entrypoint only `chown`s `/app/data` and drops privileges when started as root; as any other user it runs the binary directly, and `fsGroup` makes the volume writable.
- **`ICON_LIBRARY_URL` points at the selfh.st icons on GitHub.** The default, a jsDelivr mirror of the same repository, only serves icons it already has cached: the repository is over jsDelivr's 50 MB GitHub limit, so every other icon fails with a 403 or 429.
- **`TRUST_PROXY: "true"`**: without it Pocket ID logs and geolocates every sign-in as coming from the Envoy pod.
- **The `groups` claim is only sent when a client asks for the `groups` scope.** A client that restricts access by group must request it, or every user looks group-less.
- **`TZ` is `${CLUSTER_TIMEZONE}`** because Pocket ID formats the time in its "sign-in from a new device" email on the server, in the process's timezone. Without it the mail shows UTC. The admin UI renders times in the browser and isn't affected.
