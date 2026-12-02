#!/usr/bin/env bash
# Asks the registry for every container image and OCI chart this repository
# pins, by tag and by digest, and reports the ones it no longer has.
#
# Sources: the images flate renders from the cluster (chart defaults
# included), the docker/nas Compose files, and every ocirepository.yaml.
#
# Prints one tab-separated line per finding:
#   missing <TAB> <ref> <TAB> <registry answer>   the registry says it doesn't exist
#   error   <TAB> <ref> <TAB> <registry answer>   anything else: auth, rate limit, network
# Exit: 0 nothing missing, 1 at least one missing, 2 the list couldn't be built.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# flate gets --path below; a FLATE_PATH inherited from another checkout must not count.
unset FLATE_PATH
list="$(mktemp)"
trap 'rm -f "$list"' EXIT

list_refs() {
    flate get images --path "$root/kubernetes/clusters/main" --output json --no-progress \
        | jq -er '.[]' || return 1
    yq -N '.services[].image | select(. != null)' "$root"/docker/nas/*/docker-compose.yaml || return 1
    local url tag digest
    find "$root/kubernetes" -name ocirepository.yaml -print0 \
        | xargs -0 yq -N 'select(.kind == "OCIRepository" and .spec.ref.tag != null)
            | [.spec.url, .spec.ref.tag, .spec.ref.digest // ""] | @tsv' \
        | while IFS=$'\t' read -r url tag digest; do
            printf '%s:%s%s\n' "${url#oci://}" "$tag" "${digest:+@$digest}"
        done || return 1
}

if ! list_refs | sort -u > "$list" || [[ ! -s "$list" ]]; then
    echo "yanked-images: couldn't build the list of pinned references" >&2
    exit 2
fi
echo "yanked-images: checking $(wc -l < "$list") references" >&2

missing=0

# "missing" only on the registry's own not-found codes, so a flaky registry
# never opens an issue: everything else is retried, then reported as "error".
check() {
    local ref="$1" out attempt
    for attempt in 1 2 3; do
        if out="$(crane digest "$ref" 2>&1)"; then
            return 0
        fi
        if grep -qE 'MANIFEST_UNKNOWN|NAME_UNKNOWN' <<< "$out"; then
            printf 'missing\t%s\t%s\n' "$ref" "$(tail -n 1 <<< "$out")"
            missing=1
            return 0
        fi
        [[ $attempt -lt 3 ]] && sleep $((attempt * 5))
    done
    printf 'error\t%s\t%s\n' "$ref" "$(tail -n 1 <<< "$out")"
}

while IFS= read -r ref; do
    name="${ref%@*}"
    # A digest is checked on the repository alone, so a deleted tag doesn't hide it.
    if [[ "$ref" == *@sha256:* ]]; then
        repo="$name"
        [[ "${name##*/}" == *:* ]] && repo="${name%:*}"
        check "$repo@${ref#*@}"
    fi
    # A tag is present when the last path segment has a colon.
    if [[ "${name##*/}" == *:* ]]; then
        check "$name"
    fi
done < "$list"

exit "$missing"
