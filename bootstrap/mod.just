set default-list
set default-script
set lazy
set no-exit-message
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

controller := `talosctl config info -o yaml | yq -r -e '.endpoints[0]'`
nodes := `talosctl config info -o yaml | yq -r -e '.nodes | join (" ")'`
configs := "kubeconfig talosconfig"

[confirm('Bootstrap cluster? [y|N]')]
[doc('Bring the cluster up end to end: apply Talos config to every node, bootstrap Kubernetes, fetch the kubeconfig, apply the base manifests and CRDs, install the apps with helmfile, then store kubeconfig and talosconfig in 1Password')]
cluster: nodes k8s (kubeconfig "node") base apps kubeconfig store-configs

[confirm('Bootstrap TrueNAS? [y|N]')]
[doc('Deploy doco-cd on TrueNAS with Ansible: write the secret files it reads at startup, and start it when it is not running')]
nas:
    ansible-playbook -i "{{ source_directory() }}/../ansible/inventory.yaml" "{{ source_directory() }}/docker/nas/bootstrap.yaml"

[doc('Restore kubeconfig and talosconfig at the repository root from the 1Password item homelab-restricted/cluster, asking before overwriting a local copy that differs; needs no cluster access')]
restore-configs:
    tmpdir="$(mktemp -d)"
    trap '/bin/rm -rf "$tmpdir"' EXIT
    for f in {{ configs }}; do
        tmp="${tmpdir}/${f}"
        section="$(just bootstrap config-section "$f")"
        if ! op read -f -o "$tmp" "op://homelab-restricted/cluster/${section}/${f}" >/dev/null; then
            just log fatal "Failed to read from 1Password" "stage" "{{ recipe_name() }}" "file" "$f"
        fi
        dest="{{ justfile_dir() }}/${f}"
        if cmp -s "$tmp" "$dest"; then
            just log info "Already up to date" "stage" "{{ recipe_name() }}" "file" "$f" "expires" "$(just bootstrap cert-expiry "$f" "$dest")"
            continue
        fi
        if [[ -f "$dest" ]] && ! gum confirm "Overwrite the local ${f} with the copy from 1Password?"; then
            just log warn "Kept the local copy" "stage" "{{ recipe_name() }}" "file" "$f"
            continue
        fi
        chmod 600 "$tmp"
        /bin/mv -f "$tmp" "$dest"
        just log info "Restored from 1Password" "stage" "{{ recipe_name() }}" "file" "$f" "expires" "$(just bootstrap cert-expiry "$f" "$dest")"
    done

[doc('Store kubeconfig and talosconfig (or only the files given) from the repository root in the 1Password item homelab-restricted/cluster, creating it if missing, with each client certificate expiry and the earliest as next expiry; any change drops the expiry alert, which has to be set again in the 1Password app')]
store-configs *files=configs:
    # 1Password keeps an expiry alert outside the item's fields, and `op` can neither set it nor
    # keep it: every edit below drops the one set in the app, so count them and say so at the end
    changed=0
    if ! op item get cluster --vault homelab-restricted >/dev/null 2>&1; then
        if ! op item template get "Secure Note" | op item create --vault homelab-restricted --title cluster - >/dev/null; then
            just log fatal "Failed to create the 1Password item" "stage" "{{ recipe_name() }}" "item" "homelab-restricted/cluster"
        fi
        just log info "Created the 1Password item" "stage" "{{ recipe_name() }}" "item" "homelab-restricted/cluster"
        changed=1
    fi
    for f in {{ files }}; do
        src="{{ justfile_dir() }}/${f}"
        if [[ ! -f "$src" ]]; then
            just log fatal "Local file missing" "stage" "{{ recipe_name() }}" "file" "$f"
        fi
        section="$(just bootstrap config-section "$f")"
        expires="$(just bootstrap cert-expiry "$f" "$src")"
        # Date fields read back as a Unix timestamp, so compare the local date
        stored="$(op read "op://homelab-restricted/cluster/${section}/expires" 2>/dev/null | jq -rR 'tonumber? | localtime | strftime("%Y-%m-%d")' || true)"
        if [[ "$stored" == "$expires" ]] && cmp -s "$src" <(op read "op://homelab-restricted/cluster/${section}/${f}" 2>/dev/null); then
            just log info "Already up to date" "stage" "{{ recipe_name() }}" "file" "$f" "expires" "$expires"
            continue
        fi
        # Without a terminal on stdin, `op item edit` reads stdin as the item's JSON template, so
        # pipe it the item itself; the assignments then apply on top of it, as they would interactively
        if ! op item get cluster --vault homelab-restricted --format json \
            | op item edit cluster --vault homelab-restricted "${section}.${f}[file]=${src}" "${section}.expires[date]=${expires}" >/dev/null; then
            just log fatal "Failed to store in 1Password" "stage" "{{ recipe_name() }}" "file" "$f"
        fi
        just log info "Stored in 1Password" "stage" "{{ recipe_name() }}" "file" "$f" "expires" "$expires"
        changed=1
    done
    # 1Password allows one expiry alert per item, so `next expiry` holds the earliest section date
    next="$(for f in {{ configs }}; do op read "op://homelab-restricted/cluster/$(just bootstrap config-section "$f")/expires" 2>/dev/null || true; done \
        | jq -rRs 'split("\n") | map(tonumber?) | min | if . then localtime | strftime("%Y-%m-%d") else empty end')"
    current="$(op read "op://homelab-restricted/cluster/next expiry" 2>/dev/null | jq -rR 'tonumber? | localtime | strftime("%Y-%m-%d")' || true)"
    if [[ -z "$next" || "$next" == "$current" ]]; then
        just log info "Next expiry already up to date" "stage" "{{ recipe_name() }}" "expires" "${current:-none}"
    elif ! op item get cluster --vault homelab-restricted --format json \
        | op item edit cluster --vault homelab-restricted "next expiry[date]=${next}" >/dev/null; then
        just log fatal "Failed to store next expiry in 1Password" "stage" "{{ recipe_name() }}"
    else
        just log info "Stored next expiry in 1Password" "stage" "{{ recipe_name() }}" "expires" "$next"
        changed=1
    fi
    if (( changed )); then
        just log warn "Set the expiry alert on 'next expiry' again in the 1Password app: changing the item removed it" "stage" "{{ recipe_name() }}" "item" "homelab-restricted/cluster"
    fi

[private]
nodes:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    for n in {{ nodes }}; do
        if ! op=$(just --yes talos apply-node "$n" --insecure 2>&1); then
            if [[ "$op" == *"certificate required"* ]]; then
                just log info "Talos already configured, skipping apply of config" "stage" "{{ recipe_name() }}" "node" "$n"
                continue
            fi
            just log fatal "Failed to apply Talos configuration" "stage" "{{ recipe_name() }}" "node" "$n" "output" "$op"
        fi
    done

[private]
k8s:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    until op=$(talosctl -n "{{ controller }}" bootstrap 2>&1 || true) && [[ "$op" == *"AlreadyExists"* ]]; do
        just log info "Kubernetes bootstrap in progress. Retrying in 5 seconds..." "stage" "{{ recipe_name() }}"
        sleep 5
    done

[private]
kubeconfig lb="cilium":
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! talosctl kubeconfig -n "{{ controller }}" -f --force-context-name main {{ justfile_dir() }}; then
        just log fatal "Failed to fetch kubeconfig" "stage" "{{ recipe_name() }}"
    fi
    if [[ "{{ lb }}" != "cilium" ]]; then
        if ! kubectl config set-cluster main --server "https://{{ controller }}:6443"; then
            just log fatal "Failed to set kubectl cluster server address" "stage" "{{ recipe_name() }}"
        fi
    fi

[private]
base: api-ready nodes-ready
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! kustomize build {{ source_directory() }}/kubernetes/kustomize/manifests | just template - | kubectl apply --server-side --force-conflicts -f -; then
        just log fatal "Failed to apply manifests" "stage" "{{ recipe_name() }}"
    fi
    if ! helmfile -f "{{ source_directory() }}/kubernetes/helmfile/crds.yaml" template -q | yq ea -r -e 'select(.kind == "CustomResourceDefinition")' | kubectl apply --server-side --force-conflicts -f -; then
        just log fatal "Failed to apply base crds" "stage" "{{ recipe_name() }}"
    fi

[private]
apps:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! helmfile -f "{{ source_directory() }}/kubernetes/helmfile/apps.yaml" sync --hide-notes; then
        just log fatal "Failed to sync helmfile" "stage" "{{ recipe_name() }}"
    fi

# Wait until every apiserver answers /readyz. Helm and kubectl calls after this stage are not retried.
[private]
api-ready:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    for n in {{ nodes }}; do
        until [[ "$(curl -ks -o /dev/null -w '%{http_code}' --connect-timeout 2 "https://${n}:6443/readyz")" == "200" ]]; do
            just log info "Waiting for kube-apiserver. Retrying in 5 seconds..." "stage" "{{ recipe_name() }}" "node" "$n"
            sleep 5
        done
    done

# Wait until every node registers as Ready=False. They only become Ready=True once the CNI is healthy.
[private]
nodes-ready:
    just log info "Running stage..." "stage" "{{ recipe_name() }}"
    if ! kubectl wait nodes --for=condition=Ready=True --all --timeout=10s &>/dev/null; then
        until kubectl wait nodes --for=condition=Ready=False --all --timeout=10s &>/dev/null; do
            just log info "Nodes not available, waiting for nodes to be available. Retrying in 5 seconds..." "stage" "{{ recipe_name() }}"
            sleep 5
        done
    fi

# Print the expiry date (YYYY-MM-DD, UTC) of the client certificate in a kubeconfig or talosconfig
[private]
cert-expiry file path:
    case "{{ file }}" in
        kubeconfig)
            user="$(yq -r '.current-context as $ctx | .contexts[] | select(.name == $ctx) | .context.user' "{{ path }}")"
            end="$(USER_NAME="$user" yq -r '.users[] | select(.name == strenv(USER_NAME)) | .user.client-certificate-data' "{{ path }}" | base64 -d | openssl x509 -noout -enddate | cut -d= -f2)"
            python3 -c 'import sys, datetime; print(datetime.datetime.strptime(sys.argv[1], "%b %d %H:%M:%S %Y %Z").date())' "$end"
            ;;
        talosconfig)
            talosctl --talosconfig "{{ path }}" config info -o yaml | yq -r '.certNotAfter'
            ;;
        *)
            just log fatal "Unknown config file" "file" "{{ file }}"
            ;;
    esac

# Print the section of the 1Password item homelab-restricted/cluster that holds a config file and its expiry date
[private]
config-section file:
    case "{{ file }}" in
        kubeconfig) echo Kubernetes ;;
        talosconfig) echo Talos ;;
        *) just log fatal "Unknown config file" "file" "{{ file }}" ;;
    esac
