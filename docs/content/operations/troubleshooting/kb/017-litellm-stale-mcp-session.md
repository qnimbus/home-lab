---
description: 'A Hermes tool call fails with MCPError: Session not found while the MCP server runs'
---

# KB-017 :: Hermes gets `Session not found` from an MCP server

## Symptom

Every call Hermes makes to one MCP server fails, a scheduled check included,
and retrying doesn't help:

```text
MCPError: Session not found
```

The server's pod is running, the other MCP servers work, and so does the same
call from another client, such as Claude Code. The server logs the same
session ID on every failure:

```text
Rejected request with unknown or expired session ID: '<id>'
```

## Cause

A bug in LiteLLM ([issue #56014](https://github.com/BerriAI/litellm/issues/56014)).
For each client session, LiteLLM opens a session on the MCP server and keeps
using it. When the server's pod is replaced, by an image update for example,
the new pod doesn't know that session and answers HTTP 404. LiteLLM passes the
error on instead of opening a new session.

Only a client that was connected before the pod was replaced is affected.
Hermes stays connected, so it is the one that notices.

## Fix

Restart Hermes, which gives it a new session on LiteLLM. This interrupts
whatever chat or job it is running:

```sh
kubectl -n ai rollout restart deploy/hermes
```

A successful call from another client proves nothing: check with a call from
Hermes. A scheduled check that failed in the meantime has not looked at its
time window, so check that window too.

## Prevention

None until a LiteLLM release has the fix, proposed in
[pull request #56018](https://github.com/BerriAI/litellm/pull/56018). Until
then, restart Hermes after an MCP server restarts.

## Seen

2026-12-24: LiteLLM v1.114.2, after `unifi-network-mcp` was updated to 0.63.1.
The network watch failed twice.
