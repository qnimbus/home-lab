---
description: Hermes' scheduled checks fail with "tool discovery returned no matching tools"
---

# KB-001 :: Hermes can't find its MCP tools

## Symptom

A scheduled check of the `ops` profile reports over Signal:

```text
⚠️ Cron 'alert-watch' failed: Alertmanager alerts/silences and Flux Kustomizations, HelmReleases, and sources could not be read: tool discovery returned no matching tools.
```

It fails the same way on every run, while the MCP servers' pods run and
answer, and other agents reach the same servers through LiteLLM.

## Cause

Hermes lists its MCP tools once, when the gateway starts, and never again.
LiteLLM's aggregate `/mcp` endpoint leaves out a server it can't reach
without failing the request: the tool list comes back with a `200`, and only
its `litellm.ai/server_outcomes` says `unreachable`. So a gateway that starts
while an MCP server is down, as when the `ai` namespace's pods restart
together, registers the tools of the servers that were up and runs without
the rest until its next restart.

The registration in the log shows which servers it got: the tool names start
with `mcp__litellm__<server>_`.

```sh
kubectl -n ai exec deploy/hermes -c app -- \
  grep 'registered .* tool(s) from' /opt/data/logs/agent.log | tail -2
```

A start with LiteLLM itself down logs `registered 0 tool(s)` and
`Failed to connect to MCP server 'litellm'`.

## Fix

Restart Hermes once LiteLLM lists every server:

```sh
kubectl -n ai rollout restart deploy/hermes
```

Then check that the new registration names the missing servers, and run the
check again with the `hermes cron run <job id>` the failure message gives.
It delivers to Signal like a scheduled run.

## Prevention

The `wait-mcp` init container holds the gateway back until LiteLLM reports
every server `ok` (see [Hermes' setup](../../../platforms/kubernetes/apps/ai.md#setup)).
It gives up after 5 minutes and starts Hermes anyway, so this can still happen
when a server stays down that long: its log names the servers that were down.

```sh
kubectl -n ai logs deploy/hermes -c wait-mcp
```
