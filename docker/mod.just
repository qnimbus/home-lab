set default-list
set default-script
set no-exit-message
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

doco_url := 'https://doco-cd.vwn.app'
doco_repo := 'https://github.com/qnimbus/home-lab.git'
nas_ssh := 'truenas_admin@nas.lan.home.vwn.io'

[doc('Show the status and the last <lines> log lines of every doco-cd stack on TrueNAS')]
logs lines='20':
    key=$(op read 'op://homelab/doco-cd/API_SECRET')
    projects=$(curl -fsS -m 30 "{{ doco_url }}/v1/api/projects?all=true" -H "x-api-key: $key" | jq -r '.content[] | [.Name, .Status] | @tsv')
    for dir in "{{ source_directory() }}"/nas/*/; do
        stack=$(basename "$dir")
        status=$(awk -F '\t' -v stack="$stack" '$1 == stack { print $2 }' <<< "$projects")
        if [ -z "$status" ]; then
            just log warn "Stack not deployed" stack "$stack"
            continue
        fi
        just log info "Stack" stack "$stack" status "$status"
        ssh -n "{{ nas_ssh }}" sudo docker compose -p "$stack" logs --tail "{{ lines }}" || just log error "Could not read logs" stack "$stack"
    done

[doc('Show every container of the doco-cd stacks on TrueNAS, with its image and status')]
containers:
    key=$(op read 'op://homelab/doco-cd/API_SECRET')
    projects=$(curl -fsS -m 30 "{{ doco_url }}/v1/api/projects?all=true" -H "x-api-key: $key" | jq -r '.content[].Name')
    {
        echo 'PROJECT,SERVICE,IMAGE,STATUS'
        for dir in "{{ source_directory() }}"/nas/*/; do
            project=$(basename "$dir")
            grep -qxF "$project" <<< "$projects" || continue
            curl -fsS -m 30 "{{ doco_url }}/v1/api/project/$project" -H "x-api-key: $key" \
                | jq -r --arg project "$project" '
                    .content
                    | sort_by(.Service)
                    | to_entries[]
                    | [(if .key == 0 then $project else "" end), .value.Service, (.value.Image | sub("@sha256:.*"; "")), .value.Status]
                    | @csv'
        done
    } | gum table --print

[doc('Make doco-cd poll main now and redeploy the stacks that changed, instead of waiting for its interval')]
sync-stacks:
    key=$(op read 'op://homelab/doco-cd/API_SECRET')
    just log info "Triggering doco-cd poll run" repo "{{ doco_repo }}" ref main
    resp=$(curl -fsS -m 600 -X POST "{{ doco_url }}/v1/api/poll/run?wait=true" \
        -H "x-api-key: $key" -H 'content-type: application/json' \
        --data '[{"url": "{{ doco_repo }}", "reference": "refs/heads/main"}]')
    job=$(jq -r '.job_id' <<< "$resp")
    run=$(curl -fsS -m 30 "{{ doco_url }}/v1/api/run/$job" -H "x-api-key: $key" | jq '.content')
    status=$(jq -r '.status' <<< "$run")
    stacks=$(jq -r '[.deployments[]?.stack] | join(",")' <<< "$run")
    if [ "$status" = succeeded ]; then
        just log info "Poll run $status" job "$job" stacks "$stacks"
    else
        just log error "Poll run $status" job "$job" message "$(jq -r '.message' <<< "$run")"
        exit 1
    fi

[doc('Restart the doco-cd container on TrueNAS, with Ansible')]
restart-doco-cd:
    ansible-playbook -i "{{ source_directory() }}/../ansible/inventory.yaml" "{{ source_directory() }}/.ansible/nas/restart-doco-cd.yaml"

[doc('Stop every doco-cd stack on TrueNAS, then FRR, dexd, Traefik and doco-cd itself; they stay stopped across reboots until `just bootstrap nas` starts doco-cd')]
stop-doco-cd:
    key=$(op read 'op://homelab/doco-cd/API_SECRET')
    projects=$(curl -fsS -m 30 "{{ doco_url }}/v1/api/projects" -H "x-api-key: $key" | jq -r '.content[].Name')
    for dir in "{{ source_directory() }}"/nas/*/; do
        stack=$(basename "$dir")
        # The API is reached through Traefik: the playbook below stops the stacks that route to
        # it (FRR announces its address, dexd its name), then doco-cd's own
        case "$stack" in 00-frr | 01-dexd | 02-traefik | 99-doco-cd) continue ;; esac
        grep -qxF "$stack" <<< "$projects" || continue
        just log info "Stopping stack" stack "$stack"
        curl -fsS -m 60 -o /dev/null -X POST "{{ doco_url }}/v1/api/project/$stack/stop" -H "x-api-key: $key"
    done
    ansible-playbook -i "{{ source_directory() }}/../ansible/inventory.yaml" "{{ source_directory() }}/.ansible/nas/stop-doco-cd.yaml"

[doc('Start the llama.cpp chat server on TrueNAS (the embedding server always runs)')]
llama-start:
    just log info "Starting" container llama-server
    ssh -n "{{ nas_ssh }}" sudo docker start llama-server >/dev/null

[doc('Stop the llama.cpp chat server on TrueNAS (the embedding server always runs)')]
llama-stop:
    just log info "Stopping" container llama-server
    ssh -n "{{ nas_ssh }}" sudo docker stop llama-server >/dev/null

[doc('Show the state of the llama.cpp chat and embedding servers on TrueNAS')]
llama-status:
    ssh -n "{{ nas_ssh }}" sudo docker ps --all --filter label=com.docker.compose.project=10-llama \
        --format "'table {{ '{{' }}.Names}}\t{{ '{{' }}.Status}}\t{{ '{{' }}.Image}}'"
