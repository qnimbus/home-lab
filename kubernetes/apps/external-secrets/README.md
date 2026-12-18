# external-secrets

The External Secrets Operator, 1Password Connect and the `onepassword` ClusterSecretStore: where every runtime secret in the cluster comes from. Apps write an `ExternalSecret` against the store; nothing here is a secret itself.

Documented on the docs site: [Secrets → The `external-secrets` namespace](https://docs.clustrs.dev/infrastructure/architecture/secrets/#the-external-secrets-namespace) ([source](../../../docs/content/infrastructure/architecture/secrets.md)): how the pieces fit together, operating, and gotchas. How to write an `ExternalSecret` is in [ExternalSecret conventions](https://docs.clustrs.dev/reference/conventions/external-secrets/).

```bash
kubectl get externalsecret -A | grep -v SecretSynced   # everything that isn't synced
```
