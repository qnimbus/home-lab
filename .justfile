#!/usr/bin/env -S just --justfile

set minimum-version := '1.55.0'

set default-list
set default-script
set lazy
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

# Bootstrap workstation, cluster and NAS recipes
[group('bootstrap')]
mod bootstrap "bootstrap"

# Docs site recipes
[group('docs')]
mod docs "docs"

# Specific Docker recipes
[group('docker')]
mod docker "docker"

# GitHub Actions Recipes
[group('github')]
mod github ".github"

# Kubernetes Recipes
[group('k8s')]
mod k8s "kubernetes"

# Talos Recipes
[group('talos')]
mod talos "kubernetes/talos"

[private]
[positional-arguments]
log lvl msg *args:
    gum log -t rfc3339 -s -l "$1" "$2" "${@:3}"

[private]
template file *args:
    minijinja-cli "{{ file }}" {{ args }} | op inject
