---
description: 'A Certificate stays not ready after the cause was fixed, or fails with 404 No order for ID'
---

# KB-007 :: Certificate stuck after a failed issuance

From [bykaj's KB-009](https://docs.bykaj.com/operations/troubleshooting/kb/009-certificate-retry-backoff/), adapted to this repository. Not seen in this cluster yet.

## Symptom

A `Certificate` stays `Ready=False` after the cause was fixed. Deleting its
`CertificateRequest` creates a new one that doesn't progress either. An order
pending for days can fail with `404 No order for ID`.

## Cause

After a failed issuance, cert-manager waits about an hour before it tries
again (`status.lastFailureTime` and `status.failedIssuanceAttempts` on the
`Certificate`). Deleting the CertificateRequest doesn't skip the wait. Let's
Encrypt separately drops the authorizations of an order left pending for
days.

## Fix

Trigger a renewal, which skips the wait:

```sh
mise exec aqua:cert-manager/cmctl -- cmctl renew -n <namespace> <certificate>
```

If the order failed with `no configured challenge solvers`, check that the
domain is in a `dnsZones` selector of the
[ClusterIssuer](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/cert-manager/cert-manager/issuers/clusterissuer.yaml).

## Prevention

None: the wait is cert-manager's.
