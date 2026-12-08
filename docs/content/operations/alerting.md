---
description: Where alerts come from, how Alertmanager routes them, and how to silence one
---

# Alerting

Alerts reach a phone through Pushover. Alertmanager's configuration, its
message templates and the log alerts from vmalert are described in the
[`observability` README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md),
until that namespace moves to this site.

## Where alerts come from

- **Metrics:** `PrometheusRule`s, from the kube-prometheus-stack chart and
  from the apps that ship their own.
- **Logs:** vmalert's LogsQL rules against VictoriaLogs.
- **Flux:** every namespace's `Alert` and `Provider` from
  [`components/alerts`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/alerts)
  send Flux errors to Alertmanager.
- **Network policies:** `CiliumEgressPolicyDenied` and
  `CiliumIngressPolicyDenied` name both ends of every dropped connection (see
  [Network policies](../kubernetes/network-policies.md)).

## Where they go

| Severity       | Receiver            | Behaviour                                                    |
| -------------- | ------------------- | ------------------------------------------------------------ |
| `critical`     | `pushover-critical` | Emergency priority, repeated every minute until acknowledged |
| `info`, `none` | `null`              | Dropped                                                      |
| anything else  | `pushover`          | High priority                                                |

A firing `critical` alert mutes the `warning` with the same `alertname` in the
same namespace. Keep `critical` for what is worth being woken for.

## Silencing an alert

- **For a while** (during maintenance): a silence in the Alertmanager UI at
  `alertmanager.cluster.vwn.io`, with an end time.
- **For good** (a condition that is known and accepted): a `Silence` in
  [`silence-operator/silences/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/silence-operator/silences),
  listed in that folder's `kustomization.yaml`, with a comment saying why. Add
  it to [Known noise](troubleshooting/known-noise.md) as well.
