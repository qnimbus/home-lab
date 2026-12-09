"""Hold Hermes back until LiteLLM serves the tools of every MCP server.

Runs in the `wait-mcp` init container. Hermes lists its MCP tools once, when
the gateway starts, and LiteLLM's aggregate /mcp endpoint leaves out a server
it can't reach without failing the request. A gateway that starts while an
MCP server is down keeps going without that server's tools until its next
restart. So this asks LiteLLM for the tool list with Hermes' own key, as
Hermes will, until every server in the response's
`litellm.ai/server_outcomes` says `ok`. Which servers those are comes from the
key's team, so the check needs no list of its own.

Gives up after WAIT_MCP_TIMEOUT seconds and lets Hermes start anyway, naming
the servers still down: a server outside the cluster that is down shouldn't
keep Hermes from starting.
"""

import json
import os
import sys
import time
import urllib.request

URL = os.environ.get("LITELLM_MCP_URL", "http://litellm.ai.svc.cluster.local:4000/mcp/")
KEY = os.environ["LITELLM_API_KEY"]
TIMEOUT = int(os.environ.get("WAIT_MCP_TIMEOUT", "300"))
INTERVAL = 10
# A cold tool list through LiteLLM can take 40 seconds
REQUEST_TIMEOUT = 120


def outcomes(timeout):
    """Per-server status from one tools/list call, as {server: status}."""
    request = urllib.request.Request(
        URL,
        data=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list"}).encode(),
        headers={
            "accept": "application/json, text/event-stream",
            "content-type": "application/json",
            "x-litellm-api-key": f"Bearer {KEY}",
        },
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        body = response.read().decode()
    # A JSON body, or a server-sent event whose data line holds it
    for line in body.splitlines():
        if line.startswith("data:"):
            body = line[5:]
    meta = json.loads(body)["result"].get("_meta") or {}
    servers = meta.get("litellm.ai/server_outcomes") or {}
    return {name: outcome.get("status") for name, outcome in servers.items()}


def main():
    deadline = time.monotonic() + TIMEOUT
    while True:
        try:
            status = outcomes(min(REQUEST_TIMEOUT, max(1, deadline - time.monotonic())))
            down = sorted(name for name, state in status.items() if state != "ok")
            if status and not down:
                print(f"wait-mcp: all {len(status)} MCP servers ok: {', '.join(sorted(status))}")
                return
            problem = f"not ok: {', '.join(f'{n} ({status[n]})' for n in down)}" if down else "no MCP servers listed yet"
        except Exception as error:  # LiteLLM not up yet, or a timeout
            problem = f"LiteLLM not answering: {error}"
        if time.monotonic() + INTERVAL > deadline:
            print(f"wait-mcp: gave up after {TIMEOUT}s, starting Hermes anyway; {problem}", file=sys.stderr)
            return
        print(f"wait-mcp: {problem}; retrying in {INTERVAL}s", flush=True)
        time.sleep(INTERVAL)


if __name__ == "__main__":
    main()
