---
description: kguardian's image vulnerability scanning, turned on and off again after the broker kept running out of memory
---

# kguardian Supply-Chain Scanning

On 2026-12-06 kguardian's supply-chain scanning was turned on: it lists the
packages in every running container, matches them against a vulnerability
database, and ranks the CVEs it finds by whether the code runs. Three days
later its broker was being OOM-killed every hour or two, and on 2026-12-09
the feature was turned off again. This page has what it was, what went wrong,
and what to check before trying it again.

## What it was

kguardian ([kguardian-dev/kguardian](https://github.com/kguardian-dev/kguardian),
chart 1.29.2, broker v1.20.1) already recorded traffic, syscalls and compute
pressure. Two commits added its supply-chain features, all report-only:

- [`eab76c69`](https://github.com/qnimbus/home-lab/commit/eab76c69): the
  controllers catalog each running container's packages on the node
  (`nodeCatalog`, a `cataloger` sidecar per node), and a new
  `kguardian-supplychain` pod matches them against the Grype database, which
  it keeps on its own 8Gi volume. It also checked each image's cosign
  signature (`signatureDiscovery`). The chart requires scoped broker auth for
  this, so the broker got a token per caller (`broker.auth`).
- [`88b80453`](https://github.com/qnimbus/home-lab/commit/88b80453): the
  controllers record every executable and shared library a container uses
  (`controller.runtimeInventory.mode: full`), so a vulnerable package nothing
  has touched for 24 hours drops to the `Background` tier.
  `broker.supplychain.tiers.unknownExposureAsExposed: false` stopped
  DaemonSets and Ceph daemons ranking as P0.
- [`e88e24e3`](https://github.com/qnimbus/home-lab/commit/e88e24e3) and
  [`e9f899a6`](https://github.com/qnimbus/home-lab/commit/e9f899a6): Hermes'
  daily check reported the P0 and P1 CVEs, and warned that the tiers are
  provisional for 24 hours after a controller restart.

## Timeline

All times UTC.

- **2026-12-03** kguardian deployed
  ([`6df13af8`](https://github.com/qnimbus/home-lab/commit/6df13af8)),
  without supply-chain scanning. Broker memory stays at 60–75 MiB for the next three days.
- **2026-12-06 14:57** Supply-chain scanning live. The Grype database loads
  in 3½ minutes.
- **15:40** Runtime inventory live. From here the broker's memory climbs.
- **~21:25** The broker's CVE summary rebuild has failed 62 times in a row
  on its 30 s statement timeout, so the vulnerability overview and Hermes'
  check read data from 15:03.
- **~22:10** The CronJob `kguardian-prune-jobs`
  ([`099f2179`](https://github.com/qnimbus/home-lab/commit/099f2179)) deletes
  finished Jobs from the inventory tables. The summary refreshes at 22:16.
  Reported upstream as
  [kguardian#2073](https://github.com/kguardian-dev/kguardian/issues/2073).
- **2026-12-07 16:11** The cataloger's CPU limit removed
  ([`9d0f0527`](https://github.com/qnimbus/home-lab/commit/9d0f0527)). That
  restarted every controller, which resets the 24-hour window the tiers need.
- **2026-12-08 03:05** The Grype database update fails with "no space left
  on device". It fails again every day after.
- **2026-12-08 16:09** Changes to paperless for a CVE in the Chromium of its
  Gotenberg sidecar that is on CISA's list of exploited vulnerabilities (see
  [What stays](#what-stays)).
- **2026-12-09 02:43–10:06** The broker is OOM-killed 7 times at its 1Gi
  limit.
- **2026-12-09** Investigated, then supply-chain scanning turned off. After
  the rollout the supply-chain tables were emptied and the data of 5,167
  finished Jobs deleted by hand: the database went from 1,332 to 857 MB, and
  the next snapshot rebuilt 552 profiles instead of 5,715.

## What went wrong

### The broker ran out of memory

The broker runs on the chart's default resources (100m CPU, 256Mi request,
1Gi limit). From 2026-12-06 15:40 its memory, not file cache, rose in steps
of 100–200 MiB, each at the start of its workload-profile snapshot. The
snapshot runs every 5 minutes and rebuilds the profile of every workload
kguardian knows. The memory a run took was never given back, so the peak
after each restart was higher than the day before: about 200 MiB on
2026-12-07, 650 MiB on 2026-12-08, and over 1 GiB on 2026-12-09.

The workloads were mostly finished Jobs. kguardian rolls a Job up to its
CronJob, but a Job no CronJob owns counts as a workload of its own, and
kopiur starts one per backup run: `snapdel-nas-*` and the hourly
`<app>-<timestamp>` movers. On 2026-12-09, 5,019 of the 5,492 profiles
were such Jobs, growing by about 880 a day.

Nothing in the broker lets them go:

- The snapshot takes its candidates from `workload_containers`,
  `workload_syscalls` and the live pods. Nothing deletes rows from
  `workload_syscalls`, so a finished Job stays a candidate for good.
- Profiles expire 90 days after they were last rebuilt, and these are
  rebuilt every 5 minutes, so they never expire. The chart has no setting
  for either.
- `kguardian-prune-jobs` cleaned only `workload_containers` and
  `runtime_package_use`, which was enough for the CVE summary but not for
  the snapshot.

The Job count alone doesn't explain it. On 2026-12-05 about 2,000 Jobs were
already in every snapshot, with the broker at about 70 MiB. What changed on
2026-12-06 is the weight of a profile: it now also carries the workload's
images, vulnerabilities, signatures and runtime inventory. The kill itself
on 2026-12-09 at 10:06 came between two snapshots, from a spike too short
for Prometheus to catch. Which read caused it was never found: the broker
doesn't log requests.

### The CVE summary timed out

The broker's CVE summary works through every finding of every workload's
image. With thousands of finished kopiur Jobs, each its own workload with
the mover image's 538 findings, one statement took 186 s against the 30 s
timeout. The prune CronJob fixed this, but only by deleting rows from
kguardian's own tables, which a kguardian upgrade could break.

### The vulnerability database stopped updating

The Grype database unpacks to about 3 GB, and an update unpacks the new one
next to it. On the chart's 8Gi volume the update failed from 2026-12-08 on.
The database in use was built on 2026-12-06 06:20, and Grype treats one
older than 120 hours as too old.

## Upstream

- [kguardian#2073](https://github.com/kguardian-dev/kguardian/issues/2073)
  (open): Jobs no CronJob owns pile up as one workload per run. Two fixes
  were merged on 2026-12-27, neither released as of 2026-12-28; both are
  listed for broker 1.21.0:
    - [#2195](https://github.com/kguardian-dev/kguardian/pull/2195) ranks
      each package once per container in the CVE summary rebuild (61 s to
      14 s in upstream's test, on PostgreSQL 16).
    - [#2197](https://github.com/kguardian-dev/kguardian/pull/2197) prunes
      finished one-off Jobs and bare pods from the image inventory
      (`workload_containers`) after a day
      (`broker.imageInventory.retention.finishedRunDays`). It doesn't roll
      Jobs up to their owner, or touch `workload_syscalls`.
- [#1780](https://github.com/kguardian-dev/kguardian/pull/1780) saw the same
  pile-up ("about 400 finished Jobs") and only hid them from the workload
  list and moved live workloads to the front of the snapshot.
- [#1723](https://github.com/kguardian-dev/kguardian/pull/1723) measured
  the broker climbing to 400–1040 MiB "once supplychain data arrived", and
  fixed that cause (`MALLOC_ARENA_MAX=2`, in our broker image too).
- [#1484](https://github.com/kguardian-dev/kguardian/issues/1484) (open
  since 2026-09-07, no answer): retention doesn't cover `pod_syscalls`, one
  row per pod name, kept for good. It calls `workload_syscalls` "genuinely
  bounded" because its key is the workload's name, which doesn't hold for
  Jobs named per run.
- The documentation's Data Retention section says "`pod_syscalls` is
  retained indefinitely". It doesn't mention `workload_syscalls`, the
  workload profiles or their versions, which are kept for good as well: a
  profile expires 90 days after its last rebuild, and the snapshot rebuilds
  every profile that has syscall data.
- No issue covers broker memory growing with the number of workloads.
- The upstream README sizes the broker of its reference cluster at 512Mi
  request and 2Gi limit, twice the chart's default limit. The documentation
  says nothing about the broker's memory with supply-chain scanning on.
- On 2026-12-09 the project had merged nothing but dependency updates since
  2026-11-01.

## Other clusters

[kubesearch](https://kubesearch.dev/hr/ghcr.io-kguardian-dev-charts-kguardian)
listed 24 public repositories running kguardian on 2026-12-09:

- **One turns on supply-chain scanning**:
  [perryhuynh/homelab](https://github.com/perryhuynh/homelab/blob/main/kubernetes/apps/kguardian/kguardian/app/helmrelease.yaml),
  since 2026-11-25. Only signature discovery and image trust: no Grype
  matcher, no node catalog, no runtime inventory. It also leaves out the
  `kguardian`, `kube-system` and `media` namespaces and turns compute
  history off.
- **None sets `nodeCatalog` or `controller.runtimeInventory`.** No other
  public cluster ran the combination that ran here.
- **Six give the broker a 2Gi memory limit**, none of them with
  supply-chain scanning on: bjw-s-labs, auricom, bykaj, stevewm,
  GiorgioAresu and duhio. Two set it lower (512Mi and 640Mi), the rest keep
  the chart's 1Gi.
- **None prunes kguardian's tables.** A GitHub code search finds no
  repository outside kguardian's own that deletes from them.

## What changed

Turned off on 2026-12-09: the supply-chain component and its Grype volume,
the node catalog sidecars, runtime inventory, the tier setting,
`kguardian-prune-jobs`, and the CVE steps of Hermes' daily check. The broker
ingress policy no longer admits the supply-chain pod and the evaluator,
which only called the broker for image signature results.

### What stays

- **Broker auth**, with only the `read` and `ingest` tokens. It was added
  for supply-chain scanning, but without it any pod that can reach the
  broker can read or forge everything kguardian recorded. The 1Password
  item `kguardian` still has `BROKER_TOKEN_SUPPLYCHAIN` and
  `BROKER_TOKEN_CATALOG`, unused.
- **Dead pods are kept for 2 days**, not 30
  ([`34911398`](https://github.com/qnimbus/home-lab/commit/34911398)).
- **The compute findings in Hermes' daily check.**
- **The paperless changes**, which came out of a CVE kguardian found:
  the Dutch OCR model from an init container
  ([`8ea03b94`](https://github.com/qnimbus/home-lab/commit/8ea03b94)),
  the volumes mounted into the app container only
  ([`146bdf6e`](https://github.com/qnimbus/home-lab/commit/146bdf6e)), and
  the `paperless-egress` allowlist
  ([`d60a3651`](https://github.com/qnimbus/home-lab/commit/d60a3651)).

## Before trying it again

- **Old Jobs still pile up in the snapshot.** Run broker 1.21.0 or later, and
  check the image: the chart pins its own broker tag. It drops finished Jobs
  from the image inventory, but the snapshot also takes workloads from
  `workload_syscalls`, which nothing prunes. Those profiles should be much
  lighter without image data: about 2,000 of them ran at 70 MiB on
  2026-12-05. That isn't tested, and `runtime_executables` keeps its rows for
  30 days, so watch the snapshot's `computed=` count in the broker log next
  to the broker's memory. Delete from kguardian's tables only if memory
  follows the count.
- **Give the broker room:** 512Mi request and 2Gi limit, as upstream's
  reference cluster has, and raise `broker.readMemoryBudgetMb` with it.
- **Give Grype room:** a volume bigger than 8Gi, or one that removes the old
  database before it unpacks the new one.
- **Watch the broker's memory per snapshot** for a few days before relying
  on the results. Turn on one feature at a time (supply-chain, then runtime
  inventory) to see which one costs what.
