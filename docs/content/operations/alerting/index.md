---
description: Where alerts come from, how Alertmanager routes them to Pushover, every rule we wrote, and how to silence or add one
icon: material/bell-alert
---

# Alerting

Prometheus (kube-prometheus-stack) evaluates the metric rules, vmalert the
log rules against VictoriaLogs, and both send to Alertmanager, which pushes to
a phone through Pushover. Flux errors reach the same Alertmanager without a
rule (see [Outside the rules](#outside-the-rules)).

The implementation, such as the message templates and how vmalert finds the
Alertmanager pods, is described in the
[`observability` README](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/README.md),
until that namespace moves to this site.

## Routing

Alertmanager's whole configuration is
[`alertmanagerconfig.yaml`](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/kube-prometheus-stack/app/alertmanagerconfig.yaml).
Its UI is at `alertmanager.cluster.vwn.io`.

| Severity       | Receiver   | Behaviour                                                                        |
| -------------- | ---------- | -------------------------------------------------------------------------------- |
| `info`, `none` | `null`     | Dropped, but shown in the Alertmanager UI. Covers `Watchdog` and `InfoInhibitor` |
| anything else  | `pushover` | High priority, `critical` included. Covers `warning`, and Flux's `error`         |

- **A firing `critical` alert mutes the `warning`** with the same `alertname`
  in the same namespace. That is all that sets `critical` apart in the
  notification: an alert with both levels (`BlackboxProbeFailed`) pages once
  at each.
- **`pushover-critical` is defined but unused.** It sends at emergency
  priority, which Pushover repeats every minute until acknowledged (1h max).
  A route from `severity: critical` to it brings that back.
- **Alerts are grouped by `alertname`, `cluster` and `job`**: the first
  notification waits 1 minute for the rest of the group, a change in the group
  waits 10 minutes, and a group still firing is sent again every 24 hours. The
  cluster has no `cluster` label yet, so it doesn't split groups.
- **Resolves are sent too**, at normal priority. Pushover deletes a
  notification from the phone after 24 hours (`ttl`), when a group still
  firing has been sent again.
- **The title is the status and the `alertname`**, with the number firing.
  The message lists the group's alerts in that status only, so a resolved
  alert doesn't show up in a FIRING message: each one's `description` (or
  `summary`, or `message`), then its labels except `alertname` and
  `prometheus`, one per line. Pushover cuts a message at 1024 characters, so a
  `description` starts with what broke and where.

## Rule sources

| Source                                                                                                                                  | Alerts | Notes                                                                                                                                                                                                                  |
| --------------------------------------------------------------------------------------------------------------------------------------- | -----: | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| kube-prometheus-stack defaults                                                                                                          |   ~150 | The upstream kubernetes-mixin, node-exporter, etcd, Prometheus and Alertmanager rules; `defaultRules` left at chart defaults                                                                                           |
| [Rook Ceph](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/rook-ceph/rook-ceph/cluster/app/helmrelease.yaml)             |     88 | `createPrometheusRules`. `CephNodeDiskspaceWarning` is off and `CephNodeNetworkPacketDrops` waits 1m (see [Rook-Ceph](../../infrastructure/storage/ceph.md#why-it-is-set-this-way)) |
| [kopiur](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/kopiur/app/helmrelease.yaml)                              |     13 | The chart's `prometheusRule`: failed and stale backups and restores, repository health, the controller itself                                                                                                          |
| [tuppr](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system-upgrade/tuppr/app/helm/values.yaml)                        |      9 | The chart's `prometheusRule`: failed, stuck or blocked Talos and Kubernetes upgrades. Two more of our own, below                                                                                                       |
| [smartctl-exporter](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/smartctl-exporter/app/helm/values.yaml) |      5 | The chart's rules: disk health, media errors, spare capacity. Its temperature rule is off: the hardware rules below cover it                                                                                           |
| [crd-schema-publisher](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/system/crd-schema-publisher/app/helmrelease.yaml)  |      2 | The chart's `prometheusRule`: a stale CRD watch, a spike in errors                                                                                                                                                     |
| Our own                                                                                                                                 |     48 | Listed below; `PostgresBaseBackupMissed` and `PostgresDumpMissed` are loaded once per app that uses them                                                                                                                                                 |

Upstream rule sets change with chart upgrades. What is loaded now:
`kubectl get prometheusrules -A`, or the Alerts page in Prometheus.

## Our own rules

A rule about one app lives in that app's `prometheusrule.yaml`. A rule about
the cluster or the hardware lives in
[`kube-prometheus-stack/app/prometheusrules/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/kube-prometheus-stack/app/prometheusrules).
A log rule lives in
[vmalert's values](https://github.com/qnimbus/home-lab/blob/main/kubernetes/apps/observability/vmalert/app/helmrelease.yaml).

### Cluster and hardware

| Alert                          | Severity | Fires when                                                                                                             |
| ------------------------------ | -------- | ---------------------------------------------------------------------------------------------------------------------- |
| `CpuTemperatureCritical`       | critical | A CPU is above 90°C for 2 minutes                                                                                      |
| `CpuTemperatureWarning`        | warning  | A CPU is above 80°C for 5 minutes (AMD's Tctl reads 10°C high)                                                         |
| `DockerhubRateLimitRisk`       | warning  | More than 100 running containers use Docker Hub images                                                                 |
| `NvmeTemperatureCritical`      | critical | An NVMe drive is at the warning threshold it reports itself, for 1 minute                                              |
| `NvmeTemperatureWarning`       | warning  | An NVMe drive is within 2°C of that threshold for 5 minutes                                                            |
| `OomKilled`                    | warning  | A container restarted after an OOM kill in the last 10 minutes                                                         |
| `PodSecurityBaselineViolation` | warning  | A pod in an app namespace broke the Pod Security `baseline` in the last 10 minutes; `just k8s pss-violations` finds it |
| `ZfsPoolDegraded`              | warning  | A NAS ZFS pool is `degraded` for 5 minutes                                                                             |
| `ZfsPoolUnavailable`           | critical | A NAS ZFS pool is neither `online` nor `degraded` for 1 minute                                                         |

The temperature rules cover the NAS as well as the nodes: its node-exporter
shares the `node-exporter` job (`instance="truenas"`).

### Per app

| App                                                     | Alert                          | Severity | Fires when                                                                                                                        |
| ------------------------------------------------------- | ------------------------------ | -------- | --------------------------------------------------------------------------------------------------------------------------------- |
| blackbox-exporter                                       | `BlackboxProbeFailed`          | warning  | A probe (Home Assistant, the NAS's NFS and SMB ports, smtp-relay) fails for 5 minutes                                             |
| blackbox-exporter                                       | `BlackboxProbeFailed`          | critical | The same, for 15 minutes                                                                                                          |
| cert-manager                                            | `CertManagerAbsent`            | critical | cert-manager is gone from Prometheus for 5 minutes                                                                                |
| cert-manager                                            | `CertManagerCertExpirySoon`    | critical | A certificate is more than 7 days past its renewal time                                                                           |
| cert-manager                                            | `CertManagerCertNotReady`      | critical | A certificate is not ready for 5 minutes                                                                                          |
| cert-manager                                            | `CertManagerHittingRateLimits` | critical | Let's Encrypt answers HTTP 429, for 5 minutes                                                                                     |
| cilium                                                  | `CiliumEgressPolicyDenied`     | critical | An egress policy dropped a pod's connection in the last 10 minutes (see [Network policies](../../infrastructure/networking/network-policies.md)) |
| cilium                                                  | `CiliumIngressPolicyDenied`    | warning  | An ingress policy dropped a connection in the last 10 minutes                                                                     |
| cloudnative-pg                                          | `BackendsWaiting`              | warning  | Backends wait on locks for 5 minutes                                                                                              |
| cloudnative-pg                                          | `DatabaseDeadlockConflicts`    | warning  | A database had more than 10 deadlocks in 10 minutes                                                                               |
| cloudnative-pg                                          | `LastFailedArchiveTime`        | warning  | WAL archiving failed after its last success                                                                                       |
| cloudnative-pg                                          | `LongRunningTransaction`       | warning  | A transaction other than `pg_dump` runs for more than 5 minutes                                                                   |
| cloudnative-pg                                          | `PGDatabase`                   | warning  | A database's transaction ID age passes 300 million (wraparound)                                                                   |
| cloudnative-pg                                          | `PGReplication`                | warning  | A standby is more than 5 minutes behind the primary                                                                               |
| cloudnative-pg                                          | `ReplicaFailingReplication`    | warning  | A replica is in recovery but its WAL receiver is down                                                                             |
| cloudnative-pg                                          | `WALArchiveBacklog`            | warning  | More than 10 WAL files wait to be archived, for 15 minutes                                                                        |
| external-dns (Cloudflare)                               | `ExternalDNSStale`             | warning  | No successful sync in 90 seconds, for 15 minutes                                                                                  |
| flux-instance                                           | `FluxInstanceAbsent`           | critical | The Flux instance metric is missing for 5 minutes                                                                                 |
| flux-instance                                           | `FluxInstanceNotReady`         | critical | The Flux instance is not ready for 5 minutes                                                                                      |
| litellm                                                 | `LiteLLMKeyBudgetLow`          | warning  | A key has less than 20% of its budget left, for 15 minutes                                                                        |
| litellm                                                 | `LiteLLMModelFailing`          | warning  | A model failed at least 3 calls and answered none in 30 minutes (client errors not counted)                                       |
| litellm                                                 | `LiteLLMTeamBudgetLow`         | warning  | A team has less than 20% of its budget left, for 15 minutes                                                                       |
| mail-archiver                                           | `MailArchiverMetricsStale`     | warning  | Its metrics haven't refreshed for 15 minutes, so the sync alerts see old values                                                   |
| mail-archiver                                           | `MailArchiverNeverSynced`      | warning  | An enabled account has never synced, for 30 minutes                                                                               |
| mail-archiver                                           | `MailArchiverSyncFailures`     | warning  | Six or more sync runs failed in the last 6 hours, across all accounts                                                             |
| mail-archiver                                           | `MailArchiverSyncStale`        | warning  | An enabled account hasn't synced for 2 hours, for 15 minutes                                                                      |
| nut-exporter                                            | `UpsBatteryReplace`            | warning  | A UPS says its battery needs replacing                                                                                            |
| nut-exporter                                            | `UpsLowBattery`                | warning  | A UPS battery is below 50% for 1 minute                                                                                           |
| nut-exporter                                            | `UpsLowRuntime`                | critical | A UPS is on battery with less than 10 minutes left, for 1 minute                                                                  |
| nut-exporter                                            | `UpsOnBattery`                 | warning  | A UPS runs on battery                                                                                                             |
| [`components/database/postgres`](../../platforms/kubernetes/components.md) | `PostgresBaseBackupMissed`     | warning  | An app's last successful base backup to Garage is over 26 hours old (`mail-archiver`: 170), or its metric is missing, for an hour. One rule per app |
| [`components/database/postgres`](../../platforms/kubernetes/components.md) | `PostgresDumpMissed`           | critical | An app's nightly `pg_dump` to the NAS hasn't succeeded in 25 hours, for 15 minutes. One rule per app with `backup-local`          |
| unpoller                                                | `UnifiDeviceOffline`           | critical | A UniFi device reports an uptime of 0 for 10 minutes |
| unpoller                                                | `UnifiMetricsMissing`          | warning  | No UniFi device metrics for 15 minutes, so no other UniFi alert can fire |
| unpoller                                                | `UnifiPortDegraded`            | warning  | A watched port (uplinks, Talos nodes, NAS, access points) is down or slower than its highest speed of the past 7 days, for 10 minutes |
| unpoller                                                | `UnifiWanDegraded`             | warning  | An internet uplink is up but one of its monitors is below 99% availability, for 15 minutes |
| unpoller                                                | `UnifiWanDown`                 | critical | An internet uplink is down for 5 minutes |
| tuppr                                                   | `KubernetesUpgradePending`     | warning  | A `KubernetesUpgrade` is `Pending` for 15 minutes                                                                                 |
| tuppr                                                   | `TalosUpgradePending`          | warning  | A `TalosUpgrade` is `Pending` for 15 minutes; a schematic or install-image mismatch parks it there                                |

### Logs (vmalert)

| Alert                       | Severity | Fires when                                                                         |
| --------------------------- | -------- | ---------------------------------------------------------------------------------- |
| `SmtpRelayMailNotDelivered` | warning  | smtp-relay gave up on a message in the last hour                                   |
| `SmtpRelayMailQueued`       | warning  | smtp-relay scheduled a retry in the last hour; its queue doesn't survive a restart |

A log alert keeps firing for the hour its query looks back over, then
resolves on its own.

## Silences

- **For a while**, during maintenance: a silence in the Alertmanager UI, with
  an end time.
- **For good**, for a condition known and accepted: a `Silence` in
  [`silence-operator/silences/`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/apps/observability/silence-operator/silences),
  listed in that folder's `kustomization.yaml`. Add it to the table here and
  to [Known noise](../troubleshooting/known-noise.md), with why.

| Silence                            | Mutes                                  | Why                                                                          |
| ---------------------------------- | -------------------------------------- | ---------------------------------------------------------------------------- |
| `node-memory-high-utilization-nas` | `NodeMemoryHighUtilization` on the NAS | ZFS fills free memory with its cache, which Linux doesn't count as available |

A silenced or inhibited alert doesn't turn kromgo's Alerts badge red: the
badge counts what Alertmanager has active.

## Adding a rule

1. **Put it where it belongs**: the app's `prometheusrule.yaml` (listed in its
   `kustomization.yaml`) when it is about one app, a file in
   `kube-prometheus-stack/app/prometheusrules/` when it is about the cluster or
   the hardware, a `type: vlogs` group in vmalert's values when it is about
   log lines. Prometheus picks up a `PrometheusRule` anywhere, with no
   selector labels.
2. **`critical` for what needs action, `warning` for what can wait.** A
   `critical` alert mutes the `warning` with the same name in the same
   namespace.
3. **Write a `description` that says what broke, where, and what to look
   at**: it is the notification, and only its start may fit.
4. **Check the expression against live Prometheus** (or VictoriaLogs) first,
   over a period when it should have fired and one when it shouldn't.
5. **In a log rule, rename `k_namespace_name` to `namespace`**, so the
   inhibit rule applies to it.
6. **Add it to the tables on this page.**

## Outside the rules

- **Flux:** every namespace's `Alert` and `Provider` from
  [`components/alerts`](https://github.com/qnimbus/home-lab/tree/main/kubernetes/components/alerts)
  send `error` events of its Kustomizations, HelmReleases and sources to
  Alertmanager, apart from passing network errors. An `Alert` only sees its
  own namespace.
- **Yanked images:** the
  [Yanked Images](../../reference/tooling.md#github-actions) workflow opens a
  `type/security` issue when a registry no longer has an image or chart the
  repo pins. It runs on GitHub, so it works while the cluster is down.
