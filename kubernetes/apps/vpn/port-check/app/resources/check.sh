#!/bin/sh
# Fails when the app can't be reached on its forwarded port, or slskd has no login.
set -eu

fail() {
  echo "$APP: $1" >&2
  exit 1
}

# Asked through the app's own tunnel, so ifconfig.co connects back to the VPN address.
# Never ask without the proxy: that links this connection's address to the port.
result=$(curl -fsS --max-time 30 -x "http://$APP:8888" "https://ifconfig.co/port/$FORWARDED_PORT") ||
  fail "could not ask ifconfig.co through gluetun's proxy"
echo "$result" | grep -q '"reachable": *true' || fail "the forwarded port does not accept connections"

if [ -n "${SLSKD_API_KEY:-}" ]; then
  state=$(curl -fsS --max-time 10 -H "X-API-Key: $SLSKD_API_KEY" "http://$APP:5030/api/v0/server") || fail "the API does not answer"
  echo "$state" | grep -q '"isLoggedIn":true' || fail "not logged in to Soulseek: $state"
fi

echo "$APP: OK"
