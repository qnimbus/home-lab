---
description: 'nut-exporter crash loops with Access denied and UPS metrics stop'
---

# KB-008 :: nut-exporter crash loops with `ACCESS-DENIED`

From [bykaj's KB-012](https://docs.bykaj.com/operations/troubleshooting/kb/012-nut-exporter-access-denied/), adapted to this repository. Not seen in this cluster yet.

## Symptom

The `nut-exporter` pod crash loops with `Error: Access denied`, and the UPS
metrics and alerts stop.

## Cause

`nut-exporter` reads the UniFi UPSes through `dummy-ups` relays
(`ups-2u`, `ups-tower`), which have no username or password option and need
anonymous reads. UniFi UPS firmware 1.6.4 started enforcing the NUT server's
"credential required" setting, so every read gets `ERR ACCESS-DENIED`.
Logging in from the exporter directly doesn't help either.

## Fix

In UniFi, turn off "credential required" for the UPS's NUT server. The pod
recovers by itself. Check that anonymous reads work:

```sh
printf 'GET VAR ups ups.status\nLOGOUT\n' | nc -w5 10.10.0.101 3493
printf 'GET VAR ups_tower ups.status\nLOGOUT\n' | nc -w5 10.10.0.102 3493
```

## Prevention

None: the UPS updates its firmware by itself. Check the setting after one.
