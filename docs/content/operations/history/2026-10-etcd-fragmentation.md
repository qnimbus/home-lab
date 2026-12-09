---
description: etcdDatabaseHighFragmentationRatio firing after waves of Helm upgrades, the manual defrags and the Helm history cap, compared with bykaj's mitigations
---

# etcd fragmentation

From October 2026 `etcdDatabaseHighFragmentationRatio` fired now and then,
always within an hour or so of a wave of Renovate merges. Nothing broke: the
API stayed up, and each member's database file was far below etcd's 2 GiB
quota. etcd was defragmented by hand twice, and on 2026-11-30 every
HelmRelease was capped at 3 revisions. The alert still comes back, because
live data sits right at the alert's 100 MiB floor. This page has why, what was
done, how it compares to bykaj's cluster, which hit the same alert, and what is
left open.

## Timeline

All times UTC. Prometheus keeps 30 days, so the alert's history before
2026-11-09 is gone; the dates before that come from Git.

- **2026-10-27:** etcd defragmented by hand, the leader last, and the steps
  written down as
  [Defragmenting etcd](https://github.com/qnimbus/home-lab/blob/main/kubernetes/talos/README.md#defragmenting-etcd)
  ([`cd006753`](https://github.com/qnimbus/home-lab/commit/cd006753)), with
  the decision not to automate it.
- **2026-11-09 to 11-23:** each member's file at about 220 MiB, live data
  between 93 and 100 MiB: just under the alert's floor.
- **2026-11-25 to 11-29:** the file grows to 271 MiB and live data to
  111 MiB. The alert fires on 11-27 (14:30–14:45) and 11-28 (16:00).
- **2026-11-30 14:15 and 14:45:** the alert fires again. `talosctl etcd
  status` shows files of 295–299 MB with 114 MB in use (38%). Defragmented by
  hand, followers first: every file drops to 105–125 MB, the `RAFT TERM`
  stays at 36.
- **2026-11-30:** `maxHistory: 3` patched onto every HelmRelease
  ([`7f6ff9c0`](https://github.com/qnimbus/home-lab/commit/7f6ff9c0)).
- **2026-12-01 to 12-08:** the file grows again, from 137 to 200 MiB; live
  data stays between 100 and 108 MiB.
- **2026-12-09 11:10–11:59:** 23 Renovate PRs merged, among them app-template
  5.3.0 → 5.4.0 ([#575](https://github.com/qnimbus/home-lab/pull/575)), which
  upgrades every release built on it. **12:30:** the alert fires once. By the
  afternoon the files are 240–252 MB with 126 MB in use (50%).

## Cause

The alert is kube-prometheus-stack's etcd rule: it fires when less than half
of a member's database file is in use **and** more than 100 MiB of it is live
data, for 10 minutes. Two things meet there:

- **The file never shrinks.** Compaction frees pages inside it for reuse, but
  only a defrag gives them back. Talos doesn't defragment on its own, and a
  reboot or upgrade doesn't either. A wave of upgrades writes a new release
  Secret per HelmRelease and re-applies the charts' CRDs; the old copies stay
  live until the next compaction, so the file grows past twice the live data
  and stays there.
- **Live data hovers at the floor.** The alert only fires above 100 MiB live,
  and the cluster has sat between 93 and 126 MiB since November. Below the
  floor the same fragmentation is silent; just above it, every wave fires the
  alert.

Helm release history is the largest share of live data. Every revision is a
`helm.sh/release.v1` Secret holding the whole rendered release, chart
included. At Flux's default of 5 revisions it was about half of live data.

On 2026-12-09, nine days after the cap, there are still 277 release Secrets
for 82 releases, 58.6 MB in all, and 22 releases still keep 4 or 5 revisions.
Helm prunes old revisions only when the release is next upgraded, so the cap
takes effect release by release. The largest: external-secrets (5 revisions,
4.3 MiB), cloudnative-pg (4, 3.4 MiB), rook-ceph-operator (5, 3.4 MiB),
actions-runner-controller (3, 3.2 MiB), cert-manager (5, 3.0 MiB).

## What changed

- **A manual defrag procedure**, in the Talos README: one member at a time,
  the leader last, checking that the `RAFT TERM` doesn't change. Each defrag
  blocks its member for about a second.
- **`maxHistory: 3`** on every HelmRelease, from `cluster-apps`
  ([Defaults patched onto every app](https://github.com/qnimbus/home-lab/blob/main/kubernetes/clusters/README.md#defaults-patched-onto-every-app)).
  Three keeps the revision upgrade remediation rolls back to, plus one more
  for a manual `helm rollback`.
- **The alert's floor stays at 100 MiB.** The README says to look at the
  biggest Secrets and CRDs when live data creeps back above it, not to raise
  the floor.

## Other clusters

bykaj's cluster hit the same alert in October 2026
([etcd Fragmentation](https://docs.bykaj.com/operations/history/2026-10-etcd-fragmentation)):
files of about 410 MB with 123 MB live, Helm release Secrets 56.6 MB of it
(326 Secrets), live data hovering around the same 100 MB floor. Their
diagnosis matches ours. They changed two things in one PR,
[bykaj/home-ops#2862](https://github.com/bykaj/home-ops/pull/2862):

| Mitigation                       | bykaj                                                                                                                                                      | Here                                              |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| Manual defrag, leader last       | Yes, with `etcd forfeit-leadership` before the leader                                                                                                      | Yes, leader last without moving leadership        |
| Helm history cap                 | `maxHistory: 3` in `cluster-apps`                                                                                                                          | `maxHistory: 3` in `cluster-apps`, six weeks later |
| Scheduled defrag                 | `kube-system/etcd-defrag` CronJob: [ahrtr/etcd-defrag](https://github.com/ahrtr/etcd-defrag) v0.46.0, weekly, Sunday 04:00 Europe/Amsterdam                | None: "not automated" by decision on 2026-10-27   |
| Defrag only when needed          | `--defrag-rule 'dbQuotaUsage > 0.5 \|\| dbSizeFree > 100 MiB'`, so a member that isn't fragmented is skipped                                                | n/a                                               |
| Leadership during defrag         | `--cluster --move-leader`, 30 s between members                                                                                                            | Leader last by hand                               |
| Privileges                       | `hostNetwork` on the control-plane nodes against `https://127.0.0.1:2379`, as UID/GID 60 (Talos's etcd user, owner of `/system/secrets/etcd`), no root, all capabilities dropped, read-only root filesystem | n/a                                               |
| etcd flags (quota, compaction)   | Unchanged                                                                                                                                                  | Unchanged                                         |

Their job is modelled on joryirving/home-ops. Their alert came back once too,
a day after the fix, after a run of Cilium and Talos upgrades and before the
CronJob's first run: the same pattern as ours on 2026-12-09.

The one real difference is the scheduled defrag. The decision not to automate
(2026-10-27, and on 2026-11-30 "with live data under the alert's floor it's
rarely needed") assumed the history cap would bring live data under the floor,
so the alert would stay quiet. It hasn't: live data is 126 MiB, and it rises with
the cluster, not with Helm history alone. With live data above the floor,
every wave of upgrades can fire the alert again until someone defragments.

## Left open

- **A scheduled defrag**, like bykaj's: a CronJob on the control-plane nodes,
  with ahrtr/etcd-defrag's rule so it only touches a fragmented member. Here
  the schedule would be in UTC (see
  [Timezones](../../reference/conventions/timezones.md)). The job needs
  `hostNetwork` and a `hostPath` mount of the etcd certificates, which
  `kube-system`'s `privileged` PodSecurity level allows. If it is added, the "Not automated"
  sentence in the Talos README goes.
- **Whether the cap reaches its full effect.** The 22 releases with more than
  3 revisions shrink at their next upgrade. Recheck the release Secrets once
  they have all been upgraded:

    ```sh
    kubectl get secrets -A --field-selector type=helm.sh/release.v1 -o json \
      | jq '{count: (.items | length), mib: ([.items[].data.release | length] | add / 1048576)}'
    ```

- **What else makes up live data.** Helm history is about 59 of 126 MB; the
  rest hasn't been broken down by resource kind.
