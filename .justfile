#!/usr/bin/env -S just --justfile

set minimum-version := '1.55.0'

set default-list
set default-script
set lazy
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

# Bring the cluster and the NAS up from nothing
[group('bootstrap')]
mod bootstrap "bootstrap"

# The docs site at docs.clustrs.dev
[group('docs')]
mod docs "docs"

# The Docker Compose stacks on TrueNAS, and doco-cd, which deploys them
[group('docker')]
mod docker "docker"

# The GitHub repository: the runner workflows use, and merging pull requests
[group('github')]
mod github ".github"

# Day-2 operations on the cluster
[group('k8s')]
mod k8s "kubernetes"

# The Talos nodes: their config, upgrades, power and recovery
[group('talos')]
mod talos "kubernetes/talos"

[private]
[positional-arguments]
log lvl msg *args:
    gum log -t rfc3339 -s -l "$1" "$2" "${@:3}"

[private]
template file *args:
    minijinja-cli "{{ file }}" {{ args }} | op inject
